import Foundation
import RiffvelioDomain

extension StorageUsage {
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
        var releaseArtwork = false
        for case let url as URL in enumerator {
            try Task.checkCancellation()
            if enumerator.level == 1 {
                releaseArtwork = url.lastPathComponent == "ReleaseArtwork"
                if url.lastPathComponent == "Artwork" || releaseArtwork { continue }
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
            else if releaseArtwork { result.releaseArtwork += bytes }
            else { result.artwork += bytes }
        }
        if let failure { throw failure }
        return result
    }
}
