import Foundation

struct StorageUsage: Sendable {
    var database: Int64 = 0
    var artwork: Int64 = 0
    var total: Int64 { database + artwork }

    static func load(in directory: URL) async -> StorageUsage? {
        let worker = Task.detached(priority: .utility) { try measure(in: directory) }
        return await withTaskCancellationHandler {
            try? await worker.value
        } onCancel: { worker.cancel() }
    }

    static func measure(in directory: URL) throws -> StorageUsage {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        var failure: Error?
        guard let enumerator = FileManager.default.enumerator(at: directory,
            includingPropertiesForKeys: Array(keys), errorHandler: { _, error in
                failure = error
                return false
            }) else { throw CocoaError(.fileReadUnknown) }
        var result = StorageUsage()
        let databaseFiles = ["Library.sqlite", "Library.sqlite-wal", "Library.sqlite-shm", "Library.sqlite-journal"]
        for case let url as URL in enumerator {
            try Task.checkCancellation()
            if enumerator.level == 1 {
                if url.lastPathComponent == "Artwork" { continue }
                if try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                    enumerator.skipDescendants()
                    continue
                }
                guard databaseFiles.contains(url.lastPathComponent) else { continue }
            }
            let values = try url.resourceValues(forKeys: keys)
            guard values.isRegularFile == true else { continue }
            let bytes = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            if enumerator.level == 1 { result.database += bytes }
            else { result.artwork += bytes }
        }
        if let failure { throw failure }
        return result
    }

    static func formatted(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file, spellsOutZero: false).locale(Locale(identifier: "ru_RU")))
    }
}
