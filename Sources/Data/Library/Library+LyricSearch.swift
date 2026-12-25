import Foundation
import RiffvelioDomain
import RiffvelioNetwork

extension LibrarySQLite {
    func createLyricSearch() throws {
        let columns = try query("PRAGMA table_info(tracks)") { $0.text(1) }
        if !columns.contains("lyrics_checked") {
            try execute("ALTER TABLE tracks ADD COLUMN lyrics_checked INTEGER NOT NULL DEFAULT 0")
        }
        let exists = try query("SELECT 1 FROM sqlite_master WHERE name='lyric_search'") { $0.integer(0) }
        guard exists.isEmpty else { return }
        // lyrics is the sole text store. FTS indexes its rowid.
        try execute("""
            CREATE VIRTUAL TABLE lyric_search USING fts5(text, content='lyrics',
                content_rowid='rowid', tokenize='unicode61 remove_diacritics 2')
            """)
        try execute("""
            CREATE TRIGGER lyric_insert AFTER INSERT ON lyrics BEGIN
                INSERT INTO lyric_search(rowid,text) VALUES(new.rowid,new.text);
            END
            """)
        try execute("""
            CREATE TRIGGER lyric_delete AFTER DELETE ON lyrics BEGIN
                INSERT INTO lyric_search(lyric_search,rowid,text) VALUES('delete',old.rowid,old.text);
            END
            """)
        try execute("""
            CREATE TRIGGER lyric_update AFTER UPDATE ON lyrics BEGIN
                INSERT INTO lyric_search(lyric_search,rowid,text) VALUES('delete',old.rowid,old.text);
                INSERT INTO lyric_search(rowid,text) VALUES(new.rowid,new.text);
            END
            """)
        try execute("INSERT INTO lyric_search(lyric_search) VALUES('rebuild')")
    }
}

extension Library {
    package func searchLyrics(_ query: String) throws -> [String] {
        let words = query.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        let match = words.map { "\"" + $0 + "\"*" }.joined(separator: " AND ")
        return try db.query("""
            SELECT d.track_id FROM lyric_search JOIN lyrics d ON d.rowid=lyric_search.rowid
            JOIN current_tracks t ON t.id=d.track_id WHERE lyric_search MATCH ? ORDER BY rank
            """, [.text(match)]) { $0.text(0) }
    }

    package func onlineLyricSearch(_ query: String) async throws -> [LyricSearchHit] {
        try await GeniusSearch.search(query)
    }
}
