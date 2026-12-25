import RiffvelioDiagnostics
import RiffvelioLocalization
import Foundation
import SQLite3

struct LibraryError: LocalizedError, DiagnosticClassifiedError {
    let errorDescription: String?
    let diagnosticFailure: DiagnosticFailure
    init(_ message: String, failure: DiagnosticFailure = .unknown) {
        errorDescription = message
        diagnosticFailure = failure
    }
}

enum SQLValue {
    case blob(Data), text(String), integer(Int64), real(Double), null

    static func flag(_ value: Bool) -> Self { .integer(value ? 1 : 0) }
    static func date(_ date: Date) -> Self { .real(date.timeIntervalSince1970) }
    static func string(_ value: String?) -> Self { value.map(Self.text) ?? .null }
}

/// The owner serializes all access. A statement is never used across a suspension point.
final class LibrarySQLite {
    private let handle: OpaquePointer
    private var statements: [String: OpaquePointer] = [:]

    init(url: URL) throws {
        var connection: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil)
        guard status == SQLITE_OK, let connection else {
            Diagnostics.shared.log(.error, .databaseFailed, failure: .database, metrics: [.code: Int(status)])
            let message = String(cString: sqlite3_errmsg(connection))
            sqlite3_close(connection)
            throw LibraryError(L("could.not.open.library.database", [String(describing: message)]))
        }
        handle = connection
        sqlite3_busy_timeout(handle, 4000)
        try execute("PRAGMA foreign_keys=ON")
        try execute("PRAGMA journal_mode=WAL")
        try execute("PRAGMA synchronous=FULL")
        Diagnostics.shared.log(.info, .databaseOpened)
    }

    deinit {
        for statement in statements.values { sqlite3_finalize(statement) }
        sqlite3_close(handle)
    }

    private func failure(_ stage: DiagnosticStage) -> LibraryError {
        let trace = Diagnostics.shared.begin(.database)
        Diagnostics.shared.log(.error, .databaseFailed, failure: .database,
                               metrics: [.code: Int(sqlite3_extended_errcode(handle))], trace: trace, stage: stage)
        return LibraryError(L("library.database.error", [String(describing: String(cString: sqlite3_errmsg(handle)))]), failure: .database)
    }

    func transaction<T>(_ block: () throws -> T) throws -> T {
        let trace = Diagnostics.shared.begin(.database)
        try execute("BEGIN IMMEDIATE")
        var stage = DiagnosticStage.write
        do {
            let result = try block()
            stage = .commit
            try execute("COMMIT")
            return result
        } catch {
            if error is CancellationError { trace.failed(stage, error: error) }
            else {
                let code = sqlite3_extended_errcode(handle)
                trace.failed(stage, failure: code == SQLITE_OK ? .classify(error) : .database,
                             metrics: code == SQLITE_OK ? [:] : [.code: Int(code)])
            }
            do { try execute("ROLLBACK") }
            catch { trace.failed(.rollback, failure: .database, metrics: [.code: Int(sqlite3_extended_errcode(handle))]) }
            throw error
        }
    }

    func execute(_ sql: String, _ values: [SQLValue] = []) throws {
        _ = try query(sql, values) { _ in () }
    }

    func query<T>(_ sql: String, _ values: [SQLValue] = [], _ map: (Row) throws -> T) throws -> [T] {
        let statement: OpaquePointer
        if let cached = statements[sql] {
            statement = cached
        } else {
            var prepared: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &prepared, nil) == SQLITE_OK, let prepared else { throw failure(.prepare) }
            statement = prepared
            statements[sql] = statement
        }
        defer {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
        }
        guard sqlite3_bind_parameter_count(statement) == values.count else {
            throw LibraryError(L("invalid.query.parameter.count"))
        }
        for (index, value) in values.enumerated() {
            let column = Int32(index + 1)
            let result: Int32
            switch value {
            case .blob(let data):
                result = data.withUnsafeBytes {
                    sqlite3_bind_blob(statement, column, $0.baseAddress, Int32(data.count),
                                      unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                }
            case .text(let string):
                result = sqlite3_bind_text(statement, column, string, Int32(string.utf8.count),
                                           unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            case .integer(let integer): result = sqlite3_bind_int64(statement, column, integer)
            case .real(let number): result = sqlite3_bind_double(statement, column, number)
            case .null: result = sqlite3_bind_null(statement, column)
            }
            guard result == SQLITE_OK else { throw failure(.bind) }
        }
        var rows: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(try map(Row(statement: statement)))
            case SQLITE_DONE: return rows
            default: throw failure(.step)
            }
        }
    }

    struct Row {
        fileprivate let statement: OpaquePointer
        func vector(_ index: Int32) -> [Float]? {
            guard sqlite3_column_bytes(statement, index) == 1280 * 4,
                  let bytes = sqlite3_column_blob(statement, index) else { return nil }
            var result = [Float](repeating: 0, count: 1280)
            _ = result.withUnsafeMutableBytes { memcpy($0.baseAddress!, bytes, $0.count) }
            return result
        }
        func isNull(_ index: Int32) -> Bool { sqlite3_column_type(statement, index) == SQLITE_NULL }
        func string(_ index: Int32) -> String? {
            guard let text = sqlite3_column_text(statement, index) else { return nil }
            let buffer = UnsafeBufferPointer(start: text, count: Int(sqlite3_column_bytes(statement, index)))
            return String(decoding: buffer, as: UTF8.self)
        }
        func text(_ index: Int32) -> String { string(index) ?? "" }
        func integer(_ index: Int32) -> Int64 { sqlite3_column_int64(statement, index) }
        func flag(_ index: Int32) -> Bool { integer(index) != 0 }
        func real(_ index: Int32) -> Double { sqlite3_column_double(statement, index) }
        func date(_ index: Int32) -> Date { Date(timeIntervalSince1970: real(index)) }
    }
}
