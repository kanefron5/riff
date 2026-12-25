import Foundation
import RiffvelioDiagnostics
import RiffvelioDomain
import RiffvelioNetwork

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
        for table in ["lyrics", "lyrics_miss"] {
            let columns = try query("PRAGMA table_info(\(table))") { $0.text(1) }
            if !columns.contains("tag_key") {
                try execute("ALTER TABLE \(table) ADD COLUMN tag_key TEXT NOT NULL DEFAULT ''")
            }
        }
    }
}

extension Library {
    func downloadedLyrics(for track: Track, allowRemote: Bool = true,
                          fetch: (Track) async throws -> DownloadedLyrics? = LyricsProvider.fetch) async throws -> DownloadedLyrics? {
        let trace = Diagnostics.shared.begin(.lyrics)
        let id = track.id
        let key = try track.lyricsLookupKey.storageKey
        let cached = try trace.run(.cacheRead) {
            try db.query("SELECT text,source,url FROM lyrics WHERE track_id=? AND tag_key=?", [.text(id), .text(key)], {
            DownloadedLyrics(text: $0.text(0), source: $0.text(1), url: $0.string(2))
            }).first
        }
        if let cached {
            trace.note(.cacheRead, outcome: .hit)
            return cached
        }
        trace.note(.cacheRead, outcome: .miss)

        guard allowRemote else { trace.note(.request, outcome: .disabled); return nil }
        let source = LyricsProvider.source
        let misses = try db.query("SELECT tried_at FROM lyrics_miss WHERE track_id=? AND source=? AND tag_key=?",
                                  [.text(id), .text(source), .text(key)]) { $0.date(0) }
        if let last = misses.first, last.timeIntervalSinceNow > -86400 {
            trace.note(.cacheRead, outcome: .empty)
            return nil
        }

        let generation = lyricsGeneration
        try Task.checkCancellation()
        let result = try await trace.run(.request) { try await fetch(track) }
        try Task.checkCancellation()
        guard generation == lyricsGeneration else { trace.note(.validate, outcome: .stale); return nil }
        let current = try db.query("SELECT artist,title,album,duration FROM tracks WHERE id=?", [.text(id)]) {
            LyricsLookupKey(artist: $0.text(0), title: $0.text(1), album: $0.text(2), duration: $0.real(3))
        }.first
        guard current == track.lyricsLookupKey else { trace.note(.validate, outcome: .stale); return nil }
        if let result {
            try trace.run(.cacheWrite) { try db.transaction {
                try db.execute("""
                    INSERT INTO lyrics(track_id,source,text,url,fetched_at,tag_key) VALUES(?,?,?,?,?,?)
                    ON CONFLICT(track_id) DO UPDATE SET source=excluded.source,text=excluded.text,url=excluded.url,
                        fetched_at=excluded.fetched_at,tag_key=excluded.tag_key
                    WHERE lyrics.source != 'embedded'
                    """, [.text(id), .text(result.source), .text(result.text), .string(result.url), .date(Date()), .text(key)])
                try db.execute("DELETE FROM lyrics_miss WHERE track_id=?", [.text(id)])
            } }
        } else {
            try trace.run(.cacheWrite) {
                try db.execute("INSERT OR REPLACE INTO lyrics_miss(track_id,source,tried_at,tag_key) VALUES(?,?,?,?)",
                               [.text(id), .text(source), .date(Date()), .text(key)])
            }
        }
        return result
    }

    package func clearLyricsCache() throws {
        try db.transaction {
            try db.execute("DELETE FROM lyrics WHERE source != 'embedded'")
            try db.execute("DELETE FROM lyrics_miss")
        }
        lyricsGeneration += 1
    }
}
