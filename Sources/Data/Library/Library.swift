import RiffvelioLocalization
import Foundation
import RiffvelioDiagnostics
import RiffvelioDomain

package actor Library: LibraryRepository {
    package let directory: URL
    let db: LibrarySQLite
    var lyricsGeneration = 0
    var vectorCache: AudioVectorCache?
    private let cache: URL
    private let reader: LibraryScanner.Reader
    private var jobs: [String: (id: UUID, task: Task<LibraryScanner.Batch, Error>)] = [:]

    package init(directory: URL) throws {
        try self.init(directory: directory) { try await Metadata.read($0, cache: $1, sidecar: $2) }
    }

    init(directory: URL, reader: @escaping LibraryScanner.Reader) throws {
        self.directory = directory
        self.reader = reader
        cache = directory.appendingPathComponent("Artwork", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        db = try LibrarySQLite(url: directory.appendingPathComponent("Library.sqlite"))
        try db.createSchema()
    }

    private func sources(includeDisabled: Bool = false) throws -> [Source] {
        let rows = try db.query("""
            SELECT id,name,path,volume,relative,automatic,last_scan FROM sources
            WHERE enabled=1 OR ? ORDER BY rowid
            """, [.flag(includeDisabled)]) { row in
            Source(id: row.text(0), name: row.text(1), path: row.text(2), volumeID: row.text(3),
                   relativePath: row.text(4), automatic: row.flag(5),
                   lastScan: row.isNull(6) ? nil : row.date(6), online: false)
        }
        return try rows.map { stored in
            var source = stored
            if let url = LibraryVolumes.resolve(stored) {
                source.online = true
                if url.path != stored.path {
                    source.path = url.path
                    try db.execute("UPDATE sources SET path=? WHERE id=?", [.text(url.path), .text(source.id)])
                }
            }
            return source
        }
    }

    package func refreshSources() throws -> [Source] { try sources() }

    package func add(_ url: URL, automatic: Bool) throws -> Source {
        var source = try LibraryVolumes.source(at: url, automatic: automatic)
        let active = try sources()
        for other in active where other.online && source.path != other.path {
            let folder = URL(fileURLWithPath: source.path).pathComponents
            let existing = URL(fileURLWithPath: other.path).pathComponents
            if folder.starts(with: existing) || existing.starts(with: folder) {
                throw LibraryError(L("this.folder.overlaps.with.the", [String(describing: other.name)]))
            }
        }
        if let old = try sources(includeDisabled: true).first(where: {
            ($0.volumeID == source.volumeID && $0.relativePath == source.relativePath) ||
            ($0.online && $0.path == source.path)
        }) {
            source.id = old.id
            source.lastScan = old.lastScan
        }
        let restored = try cachedSourceIDs(source.id)
        try db.execute("""
            INSERT INTO sources(id,name,path,volume,relative,automatic,enabled) VALUES(?,?,?,?,?,?,1)
            ON CONFLICT(id) DO UPDATE SET enabled=1,automatic=excluded.automatic,path=excluded.path,
                name=excluded.name,volume=excluded.volume,relative=excluded.relative
            """, [.text(source.id), .text(source.name), .text(source.path), .text(source.volumeID),
                  .text(source.relativePath), .flag(automatic)])
        vectorCache?.invalidate(restored)
        return source
    }

    private func cachedSourceIDs(_ source: String) throws -> [String] {
        guard vectorCache != nil else { return [] }
        return try db.query("SELECT id FROM tracks WHERE source_id=? AND visible=1", [.text(source)]) { $0.text(0) }
    }

    package func setAutomatic(_ id: String, _ enabled: Bool) throws {
        try db.execute("UPDATE sources SET automatic=? WHERE id=?", [.flag(enabled), .text(id)])
    }

    package func removeSource(_ id: String) throws {
        // Keep track identities, playlist positions, likes and listening history if
        // this folder is added again. Audio files are never modified.
        let removed = try cachedSourceIDs(id)
        try db.execute("UPDATE sources SET enabled=0 WHERE id=?", [.text(id)])
        vectorCache?.invalidate(removed, removed: true)
        jobs.removeValue(forKey: id)?.task.cancel()
    }

    package func scan(_ id: String, progress: @Sendable @escaping (Int) -> Void) async throws -> ScanResult {
        let trace = Diagnostics.shared.begin(.scan)
        guard jobs[id] == nil else { throw LibraryError(L("folder.is.already.being.scanned")) }
        guard let source = try sources().first(where: { $0.id == id }), source.online else {
            throw LibraryScanner.interrupted
        }
        let previous = try db.query("""
            SELECT id,path,identity,signature,artwork,visible,lyrics_checked FROM tracks WHERE source_id=?
            """, [.text(id)]) { row in
            LibraryScanner.Previous(id: row.text(0), path: row.text(1), identity: row.text(2), signature: row.flag(6) ? row.text(3) : "",
                                    artwork: row.string(4), visible: row.flag(5))
        }
        let token = UUID()
        let task = Task.detached(priority: .utility) { [cache, reader] in
            try await LibraryScanner.run(source: source, previous: previous, cache: cache,
                                         reader: reader, trace: trace, progress: progress)
        }
        jobs[id] = (token, task)
        defer { if jobs[id]?.id == token { jobs[id] = nil } }
        let batch = try await trace.run(.enumerate) { try await withTaskCancellationHandler {
            try await task.value
        } onCancel: { task.cancel() } }
        guard jobs[id]?.id == token else { throw CancellationError() }
        try trace.run(.validate) { try batch.validate(source) }
        let date = Date()
        try trace.run(.commit) { try db.transaction {
            for change in batch.changes {
                try Task.checkCancellation()
                let item = change.item
                let tags = change.tags
                try db.execute("""
                    INSERT INTO tracks(id,source_id,path,identity,signature,title,artist,album,album_artist,
                                       genre,year,disc,number,duration,artwork,added,visible)
                    VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,1)
                    ON CONFLICT(id) DO UPDATE SET path=excluded.path,identity=excluded.identity,
                        signature=excluded.signature,title=excluded.title,artist=excluded.artist,album=excluded.album,
                        album_artist=excluded.album_artist,genre=excluded.genre,year=excluded.year,disc=excluded.disc,
                        number=excluded.number,duration=excluded.duration,artwork=excluded.artwork,visible=1
                    """, [.text(change.id), .text(id), .text(item.path), .text(item.identity), .text(item.signature),
                          .text(tags.title), .text(tags.artist), .text(tags.album), .text(tags.albumArtist),
                          .text(tags.genre), .integer(Int64(tags.year)), .integer(Int64(tags.disc)),
                          .integer(Int64(tags.number)), .real(tags.duration), .string(tags.artwork), .date(date)])
                try db.execute("UPDATE tracks SET lyrics_checked=1 WHERE id=?", [.text(change.id)])
                if let lyrics = tags.lyrics, !lyrics.isEmpty {
                    try db.execute("""
                        INSERT INTO lyrics(track_id,text,source,fetched_at,tag_key) VALUES(?,?,'embedded',?, '')
                        ON CONFLICT(track_id) DO UPDATE SET text=excluded.text,source=excluded.source,
                            fetched_at=excluded.fetched_at,tag_key=excluded.tag_key,url=NULL
                        """, [.text(change.id), .text(lyrics), .date(date)])
                } else {
                    try db.execute("DELETE FROM lyrics WHERE track_id=? AND source='embedded'", [.text(change.id)])
                }
            }
            for track in batch.restored {
                try db.execute("UPDATE tracks SET visible=1 WHERE id=?", [.text(track)])
            }
            for track in batch.missing {
                try db.execute("UPDATE tracks SET visible=0 WHERE id=?", [.text(track)])
            }
            try db.execute("UPDATE sources SET last_scan=? WHERE id=?", [.date(date), .text(id)])
            // Also covers an eject during a large transaction. Throwing here rolls it all back.
            try batch.validate(source)
        } }
        var ids = Set(batch.changes.map(\.id))
        ids.formUnion(batch.restored)
        let audioIDs = ids.subtracting(batch.artworkOnly)
        vectorCache?.invalidate(audioIDs)
        vectorCache?.invalidate(batch.missing, removed: true)
        ids.formUnion(batch.missing)
        return ScanResult(errors: batch.errors, changedIDs: ids, date: date,
                          audioChanged: !audioIDs.isEmpty || !batch.missing.isEmpty)
    }

    package func scanChanges(ids: Set<String>) throws -> (tracks: [Track], playlists: [String: Playlist]) {
        // One bound parameter also handles scans larger than SQLite's variable limit.
        let json = String(decoding: try JSONEncoder().encode(ids), as: UTF8.self)
        let tracks = try readTracks(condition: " WHERE id IN (SELECT value FROM json_each(?))", values: [.text(json)])
        // Include hidden members when identifying lists affected by removals.
        let affected = try db.query("""
            SELECT DISTINCT playlist_id FROM playlist_items WHERE track_id IN (SELECT value FROM json_each(?))
            """, [.text(json)]) { $0.text(0) }
        var lists = [String: Playlist]()
        for id in affected { lists[id] = try playlist(id: id) }
        return (tracks, lists)
    }

    private func readTracks(condition: String = "", values: [SQLValue] = []) throws -> [Track] {
        try db.query("""
            SELECT id,source_id,path,title,artist,album,album_artist,genre,year,disc,number,duration,
                   artwork,added,liked FROM current_tracks\(condition) ORDER BY added DESC,path
            """, values) { row in
            Track(id: row.text(0), sourceID: row.text(1), path: row.text(2), title: row.text(3),
                  artist: row.text(4), album: row.text(5), albumArtist: row.text(6), genre: row.text(7),
                  year: Int(row.integer(8)), disc: Int(row.integer(9)), number: Int(row.integer(10)),
                  duration: row.real(11), artwork: row.string(12), added: row.date(13),
                  liked: row.isNull(14) ? nil : row.date(14))
        }
    }

    package func playlist(id: String) throws -> Playlist? {
        try playlists(id: id).first
    }

    private func playlists(id: String?) throws -> [Playlist] {
        let values = id.map { [SQLValue.text($0)] } ?? []
        let itemFilter = id == nil ? "" : " WHERE p.playlist_id=?"
        let listFilter = id == nil ? "" : " WHERE id=?"
        var entries: [String: [String]] = [:]
        _ = try db.query("""
            SELECT p.playlist_id,p.track_id FROM playlist_items p
            JOIN current_tracks t ON t.id=p.track_id\(itemFilter) ORDER BY p.playlist_id,p.position
            """, values) { row in
            entries[row.text(0), default: []].append(row.text(1))
        }
        return try db.query("SELECT id,name FROM playlists\(listFilter) ORDER BY rowid DESC", values) { row in
            Playlist(id: row.text(0), name: row.text(1), trackIDs: entries[row.text(0)] ?? [])
        }
    }

    package func snapshot(includingHistory: Bool = true) throws -> Snapshot {
        let folders = try sources()
        let tracks = try readTracks()
        let playlists = try playlists(id: nil)
        let listens = includingHistory ? try db.query("""
            SELECT id,track_id,started,seconds,repeated,manual,skipped FROM listens ORDER BY started DESC,rowid DESC
            """) { row in
            Listen(id: row.text(0), trackID: row.text(1), started: row.date(2), seconds: row.real(3), repeated: row.flag(4), manual: row.flag(5), skipped: row.flag(6))
        } : []
        return Snapshot(sources: folders, tracks: tracks, playlists: playlists, listens: listens)
    }

    @discardableResult
    package func like(_ trackID: String, _ liked: Bool) throws -> Date? {
        let value = liked ? SQLValue.date(Date()) : .null
        return try db.query("UPDATE tracks SET liked=? WHERE id=? RETURNING liked", [value, .text(trackID)]) {
            $0.isNull(0) ? nil : $0.date(0)
        }.first ?? nil
    }

    package func setLikedDate(_ trackID: String, _ date: Date?) throws {
        try db.execute("UPDATE tracks SET liked=? WHERE id=?", [date.map(SQLValue.date) ?? .null, .text(trackID)])
    }

    private func playlistName(_ input: String) throws -> String {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LibraryError(L("enter.a.playlist.name")) }
        return name
    }

    package func createPlaylist(_ name: String) throws -> String {
        let id = UUID().uuidString
        try db.execute("INSERT INTO playlists(id,name) VALUES(?,?)", [.text(id), .text(try playlistName(name))])
        return id
    }

    package func renamePlaylist(_ id: String, _ name: String) throws {
        try db.execute("UPDATE playlists SET name=? WHERE id=?", [.text(try playlistName(name)), .text(id)])
    }

    package func deletePlaylist(_ id: String) throws {
        try db.execute("DELETE FROM playlists WHERE id=?", [.text(id)])
    }

    /// Returns the number of tracks affected by the command.
    @discardableResult
    package func editPlaylist(_ playlistID: String, _ edit: PlaylistEdit) throws -> Int {
        try db.transaction {
            let rows = try db.query("""
                SELECT p.track_id, t.id IS NOT NULL FROM playlist_items p
                LEFT JOIN current_tracks t ON t.id=p.track_id
                WHERE p.playlist_id=? ORDER BY p.position
                """, [.text(playlistID)]) { (id: $0.text(0), visible: $0.integer(1) != 0) }
            var ids = rows.map(\.id)
            let count: Int
            switch edit {
            case .append(let additions):
                var seen = Set(ids)
                ids.append(contentsOf: additions.filter { seen.insert($0).inserted })
                count = ids.count - rows.count
                guard count > 0 else { return 0 }
            case .remove(let id):
                guard let index = ids.firstIndex(of: id) else { return 0 }
                ids.remove(at: index)
                count = 1
            case .move(let id, let offset):
                // Swap visible neighbours without moving unavailable tracks.
                let visible = rows.indices.filter { rows[$0].visible }
                guard let index = visible.firstIndex(where: { ids[$0] == id }),
                      let target = visible.index(index, offsetBy: offset,
                          limitedBy: offset < 0 ? visible.startIndex : visible.endIndex),
                      target != visible.endIndex, target != index else { return 0 }
                ids.swapAt(visible[index], visible[target])
                count = 1
            }
            try db.execute("DELETE FROM playlist_items WHERE playlist_id=?", [.text(playlistID)])
            for (position, id) in ids.enumerated() {
                try db.execute("INSERT INTO playlist_items(playlist_id,position,track_id) VALUES(?,?,?)",
                               [.text(playlistID), .integer(Int64(position)), .text(id)])
            }
            return count
        }
    }

    package func deleteListens(_ ids: Set<String>) throws {
        try db.transaction {
            for id in ids {
                try db.execute("DELETE FROM listens WHERE id = ?", [.text(id)])
            }
        }
    }

    package func record(_ listen: Listen) throws {
        guard listen.seconds.isFinite, listen.seconds > 0 else { return }
        // Progress and final callbacks may arrive out of order.
        try db.execute("""
            INSERT INTO listens(id,track_id,started,seconds,repeated,manual,skipped) VALUES(?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET seconds=max(seconds,excluded.seconds), repeated=max(repeated,excluded.repeated),
            manual=max(manual,excluded.manual), skipped=max(skipped,excluded.skipped)
            """, [.text(listen.id), .text(listen.trackID), .date(listen.started), .real(listen.seconds), .flag(listen.repeated),
                  .flag(listen.manual), .flag(listen.skipped)])
    }
}

private extension LibrarySQLite {
    func createSchema() throws {
        let version = try query("PRAGMA user_version") { $0.integer(0) }.first
        if version == 1 || version == 2 {
            // Additive extension. Older Riffvelio versions require user_version=1 and
            // write explicit column lists. Defaults keep those writes valid.
            try transaction {
                try createLyricsTables()
                try createLyricSearch()
                try execute("""
                    CREATE TABLE IF NOT EXISTS loudness(
                        track_id TEXT PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
                        stamp TEXT NOT NULL, gain REAL NOT NULL) WITHOUT ROWID
                    """)
                let present = try query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='embeddings'") {
                    $0.integer(0)
                }
                guard present.isEmpty else { return }
                try execute("ALTER TABLE listens ADD COLUMN manual INTEGER NOT NULL DEFAULT 0")
                try execute("ALTER TABLE listens ADD COLUMN skipped INTEGER NOT NULL DEFAULT 0")
                try execute("""
                    CREATE TABLE embeddings(
                        track_id TEXT PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
                        version TEXT NOT NULL, stamp TEXT NOT NULL, vector BLOB NOT NULL)
                    """)
            }
            return
        }
        guard version == 0 else { throw LibraryError(L("this.library.requires.a.newer")) }
        try transaction {
            try execute("""
                CREATE TABLE sources(
                    id TEXT PRIMARY KEY, name TEXT NOT NULL, path TEXT NOT NULL, volume TEXT NOT NULL,
                    relative TEXT NOT NULL, automatic INTEGER NOT NULL, last_scan REAL, enabled INTEGER NOT NULL,
                    UNIQUE(volume,relative))
                """)
            try execute("""
                CREATE TABLE tracks(
                    id TEXT PRIMARY KEY, source_id TEXT NOT NULL REFERENCES sources(id),
                    path TEXT NOT NULL, identity TEXT NOT NULL, signature TEXT NOT NULL,
                    title TEXT NOT NULL, artist TEXT NOT NULL, album TEXT NOT NULL, album_artist TEXT NOT NULL,
                    genre TEXT NOT NULL, year INTEGER NOT NULL, disc INTEGER NOT NULL, number INTEGER NOT NULL,
                    duration REAL NOT NULL, artwork TEXT, added REAL NOT NULL, liked REAL, visible INTEGER NOT NULL,
                    UNIQUE(source_id,path))
                """)
            try execute("""
                CREATE VIEW current_tracks AS
                SELECT t.* FROM tracks t JOIN sources s ON t.source_id=s.id WHERE t.visible=1 AND s.enabled=1
                """)
            try execute("CREATE TABLE playlists(id TEXT PRIMARY KEY, name TEXT NOT NULL)")
            try execute("""
                CREATE TABLE playlist_items(
                    playlist_id TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
                    position INTEGER NOT NULL, track_id TEXT NOT NULL REFERENCES tracks(id),
                    PRIMARY KEY(playlist_id,position), UNIQUE(playlist_id,track_id))
                """)
            try execute("""
                CREATE TABLE listens(
                    id TEXT PRIMARY KEY, track_id TEXT NOT NULL REFERENCES tracks(id),
                    started REAL NOT NULL, seconds REAL NOT NULL, repeated INTEGER NOT NULL)
                """)
            try execute("CREATE INDEX listens_by_time ON listens(started)")
            try execute("PRAGMA user_version=1")
        }
        try createSchema()
    }
}
