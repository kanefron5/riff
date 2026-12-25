import Foundation
import RiffvelioDomain

struct IndexItem: Sendable {
    let id: String
    let stamp: String
    let ready: Bool

    func matches(_ url: URL) -> Bool {
        guard let file = try? LibraryScanner.Stamp(url) else { return false }
        return stamp == file.identity + ":" + file.signature
    }
}

// Owned exclusively by the Library actor. Only the initial WAL read runs
// independently. Writes that commit during that read must win over its snapshot.
final class AudioVectorCache {
    typealias Vectors = [String: [Float]]
    var loading: Task<Vectors, Error>?
    var vectors: Vectors = [:]
    var pending = Set<String>()

    init(url: URL) {
        loading = Task.detached(priority: .userInitiated) {
            try LibrarySQLite(url: url).audioVectors()
        }
    }

    func invalidate(_ ids: some Sequence<String>, removed: Bool = false) {
        for id in ids {
            vectors[id] = nil
            if removed && loading == nil { pending.remove(id) }
            else { pending.insert(id) }
        }
    }

    func saved(_ vector: [Float]?, for id: String) {
        if loading != nil {
            pending.insert(id)
        } else {
            pending.remove(id)
            vectors[id] = vector?.count == 1280 ? vector : nil
        }
    }
}

extension Library {
    // The scanner appends external artwork metadata after the first pipe.
    // Older loudness rows also contain that suffix.
    static func audioPartSQL(_ column: String) -> String {
        "substr(\(column),1,instr(\(column) || '|','|')-1)"
    }

    static let audioStampSQL = "t.identity || ':' || " + audioPartSQL("t.signature")

    fileprivate static let joinSQL = """
        FROM current_tracks t LEFT JOIN embeddings e ON e.track_id=t.id
        AND e.version=? AND e.stamp=(\(audioStampSQL))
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
        try db.query("SELECT t.id,\(Self.audioStampSQL),coalesce(length(e.vector),-1) \(Self.joinSQL)", [.text(Discogs.version)]) {
            IndexItem(id: $0.text(0), stamp: $0.text(1), ready: [0, 5120].contains($0.integer(2)))
        }
    }

    // An empty blob marks a completed silent track. Vector readers require 1280 floats.
    func save(_ vector: [Float]?, for item: IndexItem) throws {
        try Task.checkCancellation()
        let written = try db.query("""
            INSERT OR REPLACE INTO embeddings(track_id,version,stamp,vector)
            SELECT t.id,?,?,coalesce(?, X'') FROM current_tracks t WHERE t.id=? AND (\(Self.audioStampSQL))=? RETURNING track_id
            """, [.text(Discogs.version), .text(item.stamp), vector.map { .blob($0.withUnsafeBytes { Data($0) }) } ?? .null,
                  .text(item.id), .text(item.stamp)]) { $0.text(0) }
        if let id = written.first { vectorCache?.saved(vector, for: id) }
    }

    package func recommendationVectors() async throws -> [String: [Float]] {
        try Task.checkCancellation()
        let cache = vectorCache ?? AudioVectorCache(url: directory.appendingPathComponent("Library.sqlite"))
        vectorCache = cache
        if let loading = cache.loading {
            let snapshot: AudioVectorCache.Vectors
            do { snapshot = try await loading.value }
            catch {
                if vectorCache === cache { vectorCache = nil }
                throw error
            }
            guard vectorCache === cache else { throw CancellationError() }
            // Another waiter may already have published and patched this snapshot.
            if cache.loading != nil {
                cache.vectors = snapshot
                cache.loading = nil
            }
        }
        try Task.checkCancellation()
        if !cache.pending.isEmpty {
            let updates = try db.audioVectors(ids: cache.pending)
            for id in cache.pending { cache.vectors[id] = updates[id] }
            cache.pending.removeAll()
        }
        return cache.vectors
    }

    package func releaseVectors() {
        vectorCache?.loading?.cancel()
        vectorCache = nil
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

    package func resetAudio() throws {
        try db.execute("DELETE FROM embeddings")
        releaseVectors()
    }
}

// Independent WAL reader keeps ranking from delaying history writes or scans.
extension LibrarySQLite {
    func audioVectors(ids: Set<String>? = nil) throws -> [String:[Float]] {
        var result = [String:[Float]]()
        var values: [SQLValue] = [.text(Discogs.version)]
        var sql = "SELECT t.id,e.vector \(Library.joinSQL) WHERE e.vector IS NOT NULL"
        if let ids {
            // A reconnected folder can exceed the SQLite parameter limit.
            sql += " AND t.id IN (SELECT value FROM json_each(?))"
            values.append(.text(String(decoding: try JSONEncoder().encode(ids), as: UTF8.self)))
        }
        _ = try query(sql, values) {
            try Task.checkCancellation()
            result[$0.text(0)] = $0.vector(1)
        }
        return result
    }
}
