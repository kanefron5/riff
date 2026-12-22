import Foundation
import RiffDomain

struct IndexItem: Sendable {
    let id: String
    let stamp: String
    let ready: Bool

    func matches(_ url: URL) -> Bool {
        guard let file = try? LibraryScanner.Stamp(url) else { return false }
        return stamp == file.identity + ":" + file.signature
    }
}

extension Library {
    // Sidecar artwork changes must not invalidate audio.
    private static let stampSQL = "t.identity || ':' || substr(t.signature,1,instr(t.signature || '|','|')-1)"
    fileprivate static let joinSQL = """
        FROM current_tracks t LEFT JOIN embeddings e ON e.track_id=t.id
        AND e.version=? AND e.stamp=(\(stampSQL))
        """

    package func radioSeedState(_ id: String) throws -> RadioSeedState {
        let lengths = try db.query("SELECT coalesce(length(e.vector),-1) \(Self.joinSQL) WHERE t.id=?",
                                   [.text(Discogs.version), .text(id)]) { $0.integer(0) }
        switch lengths.first {
        case 5120: return .ready
        case 0: return .silent
        case nil: return .unavailable
        default: return .pending
        }
    }

    func indexItems() throws -> [IndexItem] {
        try db.query("SELECT t.id,\(Self.stampSQL),coalesce(length(e.vector),-1) \(Self.joinSQL)", [.text(Discogs.version)]) {
            IndexItem(id: $0.text(0), stamp: $0.text(1), ready: [0, 5120].contains($0.integer(2)))
        }
    }

    // An empty blob marks a completed silent track. Vector readers require 1280 floats.
    func save(_ vector: [Float]?, for item: IndexItem) throws {
        try Task.checkCancellation()
        try db.execute("""
            INSERT OR REPLACE INTO embeddings(track_id,version,stamp,vector)
            SELECT t.id,?,?,coalesce(?, X'') FROM current_tracks t WHERE t.id=? AND (\(Self.stampSQL))=?
            """, [.text(Discogs.version), .text(item.stamp), vector.map { .blob($0.withUnsafeBytes { Data($0) }) } ?? .null,
                  .text(item.id), .text(item.stamp)])
    }

    package nonisolated func albumVectors() async throws -> [String: [Float]] {
        try Task.checkCancellation()
        return try LibrarySQLite(url: directory.appendingPathComponent("Library.sqlite")).audioVectors()
    }

    package func profileVectors(ids: Set<String>) throws -> [String: [Float]] {
        var result = [String: [Float]]()
        let sql = "SELECT e.vector \(Self.joinSQL) WHERE t.id=? AND e.vector IS NOT NULL"
        for id in ids {
            try Task.checkCancellation()
            _ = try db.query(sql, [.text(Discogs.version), .text(id)]) { row in
                result[id] = row.vector(0)
            }
        }
        return result
    }

    package func resetAudio() throws { try db.execute("DELETE FROM embeddings") }
}

// Independent WAL reader keeps ranking from delaying history writes or scans.
extension LibrarySQLite {
    func audioVectors() throws -> [String:[Float]] {
        var result = [String:[Float]]()
        _ = try query("SELECT t.id,e.vector \(Library.joinSQL) WHERE e.vector IS NOT NULL", [.text(Discogs.version)]) {
            result[$0.text(0)] = $0.vector(1)
        }
        return result
    }
}
