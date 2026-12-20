import Foundation
import RiffDomain
import RiffNetwork

extension LibrarySQLite {
    func createLyricsTables() throws {
        try execute("""
            CREATE TABLE IF NOT EXISTS lyrics(
                track_id TEXT PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
                source TEXT NOT NULL, text TEXT NOT NULL, url TEXT, fetched_at REAL NOT NULL)
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS lyrics_miss(
                track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
                source TEXT NOT NULL, tried_at REAL NOT NULL,
                PRIMARY KEY(track_id,source))
            """)
    }
}

extension Library {
    func downloadedLyrics(for track: Track,
                          fetch: (Track) async throws -> DownloadedLyrics? = LyricsProvider.fetch) async throws -> DownloadedLyrics? {
        let id = track.id
        if let cached = try db.query("SELECT text,source,url FROM lyrics WHERE track_id=?", [.text(id)], {
            DownloadedLyrics(text: $0.text(0), source: $0.text(1), url: $0.string(2))
        }).first { return cached }

        let source = LyricsProvider.source
        let misses = try db.query("SELECT tried_at FROM lyrics_miss WHERE track_id=? AND source=?",
                                  [.text(id), .text(source)]) { $0.date(0) }
        if let last = misses.first, last.timeIntervalSinceNow > -86400 { return nil }

        let generation = lyricsGeneration
        try Task.checkCancellation()
        let result = try await fetch(track)
        try Task.checkCancellation()
        guard generation == lyricsGeneration else { return nil }
        if let result {
            try db.transaction {
                try db.execute("""
                    INSERT OR REPLACE INTO lyrics(track_id,source,text,url,fetched_at) VALUES(?,?,?,?,?)
                    """, [.text(id), .text(result.source), .text(result.text), .string(result.url), .date(Date())])
                try db.execute("DELETE FROM lyrics_miss WHERE track_id=?", [.text(id)])
            }
        } else {
            try db.execute("INSERT OR REPLACE INTO lyrics_miss(track_id,source,tried_at) VALUES(?,?,?)",
                           [.text(id), .text(source), .date(Date())])
        }
        return result
    }

    package func clearLyricsCache() throws {
        try db.transaction {
            try db.execute("DELETE FROM lyrics")
            try db.execute("DELETE FROM lyrics_miss")
        }
        lyricsGeneration += 1
    }
}
