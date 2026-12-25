import Foundation
import XCTest
@testable import AppState
@testable import AudioSupport
@testable import HistoryFeature
@testable import ProfileFeature
@testable import RiffvelioData
@testable import RiffvelioDomain
@testable import RiffvelioNetwork
@testable import RiffvelioPlayback

final class LibraryTests: XCTestCase {
    @MainActor
    func testUndoFavoriteRemovalRestoresOriginalDateAndPosition() async throws {
        let db = try library()
        try write("first.mp3", "First")
        try write("second.mp3", "Second")
        try write("third.mp3", "Third")
        let source = try await db.add(music, automatic: false)
        _ = try await db.scan(source.id) { _ in }
        let tracks = try await db.snapshot().tracks.sorted { $0.title < $1.title }
        XCTAssertEqual(tracks.count, 3)
        let dates = [Date(timeIntervalSince1970: 100), Date(timeIntervalSince1970: 200), Date(timeIntervalSince1970: 300)]
        for (track, date) in zip(tracks, dates) { try await db.setLikedDate(track.id, date) }
        let store = Store(library: db, systemIntegration: false)
        try await store.reload(index: false)
        let original = store.catalog.favorites.map(\.id)
        store.removeFavoriteWithUndo(tracks[1])
        await store.finishWrites()
        XCTAssertNotNil(store.toastUndo)
        XCTAssertEqual(store.catalog.favorites.count, 2)
        store.undoMessage()
        await store.finishWrites()
        XCTAssertEqual(store.catalog.favorites.map(\.id), original)
        let saved = try await db.snapshot().tracks.first { $0.id == tracks[1].id }
        XCTAssertEqual(saved?.liked, dates[1])
        await store.shutdown()
    }

    @MainActor
    func testLaunchLoadsCatalogBeforeShowingEmptyState() async throws {
        let db = try library()
        let empty = Store(library: db, systemIntegration: false)
        XCTAssertEqual(empty.libraryLaunchState, .loading)
        await empty.start()
        XCTAssertEqual(empty.libraryLaunchState, .loaded)
        XCTAssertTrue(empty.catalog.tracks.isEmpty)
        await empty.shutdown()

        let source = try await db.add(music, automatic: true)
        try write("song.mp3", "Песня")
        _ = try await db.scan(source.id) { _ in }
        let populated = Store(library: db, systemIntegration: false)
        XCTAssertEqual(populated.libraryLaunchState, .loading)
        await populated.start()
        XCTAssertEqual(populated.libraryLaunchState, .loaded)
        XCTAssertEqual(populated.catalog.tracks.count, 1)
        await populated.shutdown()
    }

    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("RiffvelioLibrary-\(UUID().uuidString)", isDirectory: true)
    private var music: URL { root.appendingPathComponent("Новая музыка", isDirectory: true) }
    private var data: URL { root.appendingPathComponent("Database", isDirectory: true) }
    private let files = FileManager.default

    private actor Reader {
        var count = 0

        func read(_ url: URL, _ sidecar: URL?) throws -> AudioTags {
            count += 1
            let title = try String(contentsOf: url, encoding: .utf8)
            guard title != "corrupt" else { throw Metadata.Failure.unreadable }
            let cover = try sidecar.map { try String(contentsOf: $0, encoding: .utf8) }
            var tags = AudioTags(title: title, artist: "Артист", album: "Альбом", albumArtist: "Группа",
                             genre: cover ?? "Рок", year: 2003, disc: 1, number: 2, duration: 123.5, artwork: nil)
            if title == "Embedded" { tags.lyrics = "Мне чтобы кончить песню" }
            return tags
        }
    }

    func testSessionGapExcludesPlaybackTime() {
        let now = Date()
        let events = [0, 7259, 14519].map {
            Listen(id: String($0), trackID: "a", started: now.addingTimeInterval(-Double($0)),
                   seconds: 60, repeated: false)
        }
        XCTAssertEqual(HistorySession.group(events).map { $0.events.map(\.id) }, [["0", "7259"], ["14519"]])
    }

    @MainActor
    func testDeletionPreservesEarlierPlayAndIgnoresQueuedProgress() async throws {
        let db = try library()
        let source = try await db.add(music, automatic: true)
        try write("song.mp3", "Песня")
        _ = try await db.scan(source.id) { _ in }
        let state = try await db.snapshot()
        let track = try XCTUnwrap(state.tracks.first)
        let store = try Store(library: Library(directory: data), systemIntegration: false)
        let old = Listen(id: "old", trackID: track.id, started: .distantPast, seconds: 20, repeated: false)
        var current = Listen(id: "new", trackID: track.id, started: .now, seconds: 10, repeated: true)
        store.player.onListen(old)
        var other = current
        other.id = "other"
        store.player.onListen(other)
        store.player.onListen(current)
        store.deleteListens(["new", "other"])
        current.seconds += 5
        store.player.onListen(current)
        await store.shutdown()
        XCTAssertEqual(store.listens.map(\.id), ["old"])
        let saved = try await library().snapshot()
        XCTAssertEqual(saved.listens.map(\.id), ["old"])
    }

    @MainActor
    func testReportInvalidationForDeletePeriodAndMidnight() async throws {
        let db = try library()
        let source = try await db.add(music, automatic: true)
        try write("song.mp3", "Song")
        _ = try await db.scan(source.id) { _ in }
        let store = Store(library: db, systemIntegration: false)
        try await store.reload()
        let track = try XCTUnwrap(store.catalog.tracks.first)
        let calendar = Calendar.current
        let now = calendar.startOfDay(for: Date()).addingTimeInterval(3600)
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: now))
        let first = try XCTUnwrap(calendar.date(byAdding: .day, value: -6, to: now))
        let old = Listen(id: "old", trackID: track.id, started: first, seconds: 20, repeated: false)
        var latest = Listen(id: "new", trackID: track.id, started: now, seconds: 5, repeated: true)
        let history = ReportModel<HistoryViewModel>()
        let profile = ReportModel<MusicProfile>()
        func check(_ days: Int, _ date: Date) async throws {
            let key = ReportKey(store: store, days: days, now: date)
            await history.update(key, store: store, now: date)
            await profile.update(key, store: store, now: date)
            let current = try XCTUnwrap(history.value)
            let reference = HistoryViewModel(history: store.listens, catalog: store.catalog,
                                             days: days, now: date, calendar: calendar)
            func order(_ report: HistoryViewModel) -> [String] {
                report.rows.map {
                    switch $0 {
                    case .session(let group): return group.ids.joined(separator: ",")
                    case .event(let event): return event.id + String(event.seconds)
                    }
                }
            }
            XCTAssertEqual(order(current), order(reference))
            XCTAssertEqual(current.stats.totalSeconds, reference.stats.totalSeconds)
            XCTAssertEqual(current.stats.days, reference.stats.days)
            XCTAssertEqual(profile.value?.total, reference.stats.totalSeconds)
        }
        store.record(old)
        store.record(latest)
        try await check(7, now)
        let firstLayout = history.value?.layoutID
        let before = profile.value
        latest.seconds += 5
        store.record(latest)
        try await check(7, now)
        XCTAssertEqual(history.value?.layoutID, firstLayout)
        XCTAssertTrue(profile.value === before)
        let olderRequest = Task {
            await history.update(ReportKey(store: store, days: 0, now: now), store: store, now: now)
        }
        await Task.yield()
        olderRequest.cancel()
        try await check(7, tomorrow)
        await olderRequest.value
        XCTAssertEqual(history.key, ReportKey(store: store, days: 7, now: tomorrow))
        XCTAssertEqual(history.value?.count, 1)
        try await check(0, tomorrow)
        XCTAssertEqual(history.value?.count, 2)
        store.deleteListens([latest.id])
        await store.finishWrites()
        try await check(0, tomorrow)
        XCTAssertEqual(profile.value?.total, 20)
        await store.shutdown()
    }

    private let reader = Reader()

    private func library() throws -> Library {
        try Library(directory: data, reader: { [reader] url, _, image in try await reader.read(url, image) })
    }

    override func setUpWithError() throws {
        try files.createDirectory(at: music, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: root)
    }

    @discardableResult
    private func write(_ name: String, _ contents: String) throws -> URL {
        let url = music.appendingPathComponent(name)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    @MainActor
    func testPlaylistEditsAfterRescanWithStaleCatalog() async throws {
        let db = try library()
        let source = try await db.add(music, automatic: true)
        try write("a.mp3", "A")
        let file = try write("b.mp3", "B")
        try write("c.mp3", "C")
        _ = try await db.scan(source.id) { _ in }
        let tracks = try await db.snapshot().tracks
        let a = try XCTUnwrap(tracks.first { $0.title == "A" })
        let b = try XCTUnwrap(tracks.first { $0.title == "B" })
        let c = try XCTUnwrap(tracks.first { $0.title == "C" })
        let id = try await db.createPlaylist("Mix")
        try await db.editPlaylist(id, .append([a.id, b.id]))

        let parked = root.appendingPathComponent("b.mp3")
        try files.moveItem(at: file, to: parked)
        _ = try await db.scan(source.id) { _ in }
        let store = Store(library: db, systemIntegration: false)
        try await store.reload(index: false)
        let stale = try XCTUnwrap(store.catalog.playlists.first)
        XCTAssertEqual(stale.trackIDs, [a.id])

        try files.moveItem(at: parked, to: file)
        _ = try await db.scan(source.id) { _ in }
        store.append([c, c], to: stale)
        await store.finishWrites()
        let reopened = try await library().snapshot()
        XCTAssertEqual(reopened.playlists.first?.trackIDs, [a.id, b.id, c.id])

        store.change(a, in: stale)
        store.change(a, in: stale)
        await store.shutdown()
        let removed = try await db.snapshot()
        XCTAssertEqual(removed.playlists.first?.trackIDs, [b.id, c.id])

        try await db.editPlaylist(id, .append([a.id]))
        try await db.editPlaylist(id, .move(c.id, offset: -1))
        try files.moveItem(at: file, to: parked)
        _ = try await db.scan(source.id) { _ in }
        try await db.editPlaylist(id, .move(c.id, offset: 1))
        try files.moveItem(at: parked, to: file)
        _ = try await db.scan(source.id) { _ in }
        let restored = try await library().snapshot()
        XCTAssertEqual(restored.playlists.first?.trackIDs, [a.id, b.id, c.id])
    }

    @MainActor
    func testIncrementalEditsAndScansMatchFreshCatalog() async throws {
        let db = try library()
        let source = try await db.add(music, automatic: true)
        let file = try write("a.mp3", "A")
        try write("b.mp3", "B")
        _ = try await db.scan(source.id) { _ in }
        let store = Store(library: db, systemIntegration: false)
        try await store.reload()
        let a = try XCTUnwrap(store.catalog.tracks.first { $0.title == "A" })
        let b = try XCTUnwrap(store.catalog.tracks.first { $0.title == "B" })
        let history = store.historyRevision
        func verify() async throws {
            let state = try await db.snapshot()
            var full = Catalog(state.tracks, state.playlists)
            let current = store.catalog
            XCTAssertEqual(current.tracks, full.tracks)
            XCTAssertEqual(current.byID, full.byID)
            XCTAssertEqual(current.favorites, full.favorites)
            XCTAssertEqual(current.albums, full.albums)
            XCTAssertEqual(current.albumKeys, full.albumKeys)
            XCTAssertEqual(current.artists, full.artists)
            XCTAssertEqual(current.sourceCounts, full.sourceCounts)
            XCTAssertEqual(current.playlists, full.playlists)
            full.albumArtistsOnly = true
            var grouped = current
            grouped.albumArtistsOnly = true
            for name in full.artistNames {
                XCTAssertEqual(grouped.items(.artist(name)), full.items(.artist(name)))
            }
            XCTAssertEqual(store.historyRevision, history)
            XCTAssertNil(store.alert)
        }
        let analysis = store.audioRevision
        store.favorite(a)
        store.create("Mix", with: [a.id, b.id])
        await store.finishWrites()
        let list = try XCTUnwrap(store.catalog.playlists.first)
        store.rename(list, to: "Renamed")
        store.create("Unaffected", with: [b.id])
        await store.finishWrites()
        try await verify()
        let revision = store.catalog.revision
        let date = store.sources.first?.lastScan
        let unchanged = try await db.scan(source.id) { _ in }
        XCTAssertTrue(unchanged.changedIDs.isEmpty)
        try await store.applyScan(unchanged, sourceID: source.id)
        XCTAssertNotEqual(store.sources.first?.lastScan, date)
        XCTAssertEqual(store.catalog.revision, revision)
        XCTAssertEqual(store.audioRevision, analysis)

        let parked = root.appendingPathComponent("a.mp3")
        try files.moveItem(at: file, to: parked)
        try write("c.mp3", "New")
        let delta = try await db.scan(source.id) { _ in }
        XCTAssertTrue(delta.changedIDs.contains(a.id))
        XCTAssertFalse(delta.changedIDs.contains(b.id))
        let affected = try await db.scanChanges(ids: delta.changedIDs)
        XCTAssertEqual(Set(affected.playlists.keys), [list.id])
        async let applying: Void = store.applyScan(delta, sourceID: source.id)
        store.favorite(b)
        await store.finishWrites()
        try await applying
        XCTAssertEqual(store.catalog.playlists.last?.trackIDs, [b.id])
        try await verify()

        try files.moveItem(at: parked, to: file)
        try write("b.mp3", "Updated title")
        let restored = try await db.scan(source.id) { _ in }
        try await store.applyScan(restored, sourceID: source.id)
        XCTAssertEqual(store.catalog.playlists.last?.trackIDs, [a.id, b.id])
        XCTAssertEqual(store.catalog.byID[b.id]?.title, "Updated title")
        try await verify()
        store.favorite(a)
        store.favorite(a)
        await store.finishWrites()
        try await verify()
        await store.shutdown()
    }

    func testSQLiteRelationshipsPersistAcrossLaunches() async throws {
        let first = try library()
        let source = try await first.add(music, automatic: true)
        try write("01.MP3", "Первый")
        try write("Альбом/02.flac", "Второй")
        try write("Альбом/.hidden.mp3", "Скрытый")
        try write("Альбом/ignore.txt", "Текст")
        try files.createSymbolicLink(at: music.appendingPathComponent("loop"), withDestinationURL: music)
        _ = try await first.scan(source.id) { _ in }
        let state = try await first.snapshot()
        XCTAssertEqual(state.tracks.count, 2)
        let one = try XCTUnwrap(state.tracks.first { $0.title == "Первый" })
        let two = try XCTUnwrap(state.tracks.first { $0.title == "Второй" })
        XCTAssertEqual(two.path, "Альбом/02.flac")
        XCTAssertEqual(two.duration, 123.5)
        try await first.setAutomatic(source.id, false)
        try await first.like(two.id, true)
        let list = try await first.createPlaylist("Избранное")
        try await first.renamePlaylist(list, "  На USB  ")
        try await first.editPlaylist(list, .append([two.id, one.id, one.id]))
        do {
            try await first.editPlaylist(list, .append(["unknown-id"]))
            XCTFail("Foreign key violation should roll back the playlist edit")
        } catch { }
        var play = Listen(id: "first", trackID: two.id, started: Date(), seconds: 7.5, repeated: false)
        try await first.record(play)
        play.seconds = 22
        try await first.record(play)
        play.seconds = 14
        try await first.record(play)
        play.id = "loop"
        play.started.addTimeInterval(30)
        play.repeated = true
        try await first.record(play)

        let reopened = try library()
        let result = try await reopened.snapshot()
        XCTAssertEqual(result.sources.first?.automatic, false)
        XCTAssertNotNil(result.sources.first?.lastScan)
        XCTAssertEqual(result.tracks.filter { $0.liked != nil }.map(\.id), [two.id])
        XCTAssertEqual(result.playlists, [Playlist(id: list, name: "На USB", trackIDs: [two.id, one.id])])
        XCTAssertEqual(result.listens.map(\.seconds), [14, 22])
        XCTAssertEqual(result.listens.map(\.repeated), [true, false])
        try await reopened.deletePlaylist(list)
        try await reopened.like(two.id, false)
        let edited = try await reopened.snapshot()
        XCTAssertTrue(edited.playlists.isEmpty)
        XCTAssertTrue(edited.tracks.allSatisfy { $0.liked == nil })
        XCTAssertEqual(edited.listens.count, 2)
    }

    func testIncrementalReadAndReappearance() async throws {
        let db = try library()
        let url = try write("song.m4a", "Первый")
        let source = try await db.add(music, automatic: false)
        _ = try await db.scan(source.id) { _ in }
        let initial = try await db.snapshot()
        let track = try XCTUnwrap(initial.tracks.first)
        let list = try await db.createPlaylist("Mix")
        try await db.editPlaylist(list, .append([track.id]))
        try await db.like(track.id, true)
        _ = try await db.scan(source.id) { _ in }
        let count = await reader.count
        XCTAssertEqual(count, 1)
        try write("FOLDER.jpg", "first")
        _ = try await db.scan(source.id) { _ in }
        try write("FOLDER.jpg", "changed")
        _ = try await db.scan(source.id) { _ in }
        let changed = try await db.snapshot()
        XCTAssertEqual(changed.tracks.first?.genre, "changed")
        let countAfterChange = await reader.count
        XCTAssertEqual(countAfterChange, 3)

        let renamed = music.appendingPathComponent("Переименован.m4a")
        try files.moveItem(at: url, to: renamed)
        _ = try await db.scan(source.id) { _ in }
        let moved = try await db.snapshot()
        XCTAssertEqual(moved.tracks.first?.id, track.id)
        XCTAssertEqual(moved.tracks.first?.path, renamed.lastPathComponent)

        try write(renamed.lastPathComponent, "corrupt")
        let result = try await db.scan(source.id) { _ in }
        XCTAssertEqual(result.errors, 1)
        let damaged = try await db.snapshot()
        XCTAssertEqual(damaged.tracks.first?.title, track.title)
        try files.removeItem(at: renamed)
        _ = try await db.scan(source.id) { _ in }
        let absent = try await db.snapshot()
        XCTAssertTrue(absent.tracks.isEmpty)
        XCTAssertEqual(absent.playlists.first?.trackIDs, [])
        try write(renamed.lastPathComponent, "Возврат")
        _ = try await db.scan(source.id) { _ in }
        let restored = try await db.snapshot()
        XCTAssertEqual(restored.tracks.first?.id, track.id)
        XCTAssertEqual(restored.tracks.first?.title, "Возврат")
        XCTAssertNotNil(restored.tracks.first?.liked)
        XCTAssertEqual(restored.playlists.first?.trackIDs, [track.id])
    }

    func testEjectDuringScanAndOfflineLaunchDoNotMutateCatalog() async throws {
        let db = try library()
        let folder = music
        let disconnected = root.appendingPathComponent("disconnected")
        let source = try await db.add(folder, automatic: true)
        try write("song.flac", "Первый")
        _ = try await db.scan(source.id) { _ in }
        let state = try await db.snapshot()
        let track = try XCTUnwrap(state.tracks.first)
        try await db.like(track.id, true)
        let playlist = try await db.createPlaylist("Проверка")
        try await db.editPlaylist(playlist, .append([track.id]))
        try await db.record(.init(id: "1", trackID: track.id, started: Date(), seconds: 12, repeated: false))
        let before = try await db.snapshot()
        try write("new.mp3", "Второй")
        do {
            _ = try await db.scan(source.id) { _ in
                try? FileManager.default.moveItem(at: folder, to: disconnected)
            }
            XCTFail("An interrupted enumeration must never commit")
        } catch { }
        let reopened = try library()
        do {
            _ = try await reopened.scan(source.id) { _ in }
            XCTFail("An offline scan must fail")
        } catch { }
        let offline = try await reopened.snapshot()
        XCTAssertEqual(offline.sources.first?.online, false)
        XCTAssertEqual(offline.sources.first?.lastScan, before.sources.first?.lastScan)
        XCTAssertEqual(offline.tracks, before.tracks)
        XCTAssertEqual(offline.playlists, before.playlists)
        XCTAssertEqual(offline.listens.map(\.id), ["1"])
        try files.moveItem(at: disconnected, to: folder)
        let reconnected = try await reopened.refreshSources()
        XCTAssertEqual(reconnected.first?.online, true)
        let returned = try await reopened.snapshot()
        XCTAssertEqual(returned.tracks, before.tracks)
        _ = try await reopened.scan(source.id) { _ in }
        let rescanned = try await reopened.snapshot()
        XCTAssertEqual(rescanned.tracks.count, 2)
        XCTAssertEqual(rescanned.playlists, before.playlists)
    }

    func testVolumeIdentityAndReadding() async throws {
        let db = try library()
        let url = try write("Nested/song.mp3", "Трек")
        let source = try await db.add(music, automatic: false)
        let same = try await db.add(music, automatic: true)
        XCTAssertEqual(same.id, source.id)
        XCTAssertTrue(same.automatic)
        do {
            _ = try await db.add(url.deletingLastPathComponent(), automatic: false)
            XCTFail("Overlapping paths lead to duplicated tracks")
        } catch { }
        let base = try XCTUnwrap(music.resourceValues(forKeys: [.volumeURLKey]).volume)
        var staleMount = source
        staleMount.path = root.appendingPathComponent("old volume").path
        XCTAssertEqual(LibraryVolumes.resolve(staleMount, mountedRoots: [base])?.path, source.path)
        // A user can select the entire mounted volume instead of a subfolder.
        staleMount.relativePath = ""
        XCTAssertEqual(LibraryVolumes.resolve(staleMount, mountedRoots: [base])?.path, base.path)
        var wrongVolume = source
        wrongVolume.volumeID = UUID().uuidString
        XCTAssertNil(LibraryVolumes.resolve(wrongVolume, mountedRoots: [base]))
        _ = try await db.scan(source.id) { _ in }
        let first = try await db.snapshot()
        try await db.removeSource(source.id)
        let removed = try await db.snapshot()
        XCTAssertTrue(removed.sources.isEmpty)
        XCTAssertTrue(removed.tracks.isEmpty)
        XCTAssertTrue(files.fileExists(atPath: url.path))
        let restored = try await db.add(music, automatic: false)
        XCTAssertEqual(restored.id, source.id)
        let current = try await db.snapshot()
        XCTAssertEqual(first.tracks, current.tracks)
    }

    func testRealTagsAndArtworkSurviveDisconnect() async throws {
        guard let ffmpeg = AudioTools.url("ffmpeg") else { throw XCTSkip("FFmpeg нужен для создания тестовых файлов") }
        func generate(_ arguments: [String]) throws {
            let process = Process()
            process.executableURL = ffmpeg
            process.arguments = ["-nostdin", "-v", "error", "-y"] + arguments
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        let album = music.appendingPathComponent("Альбом", isDirectory: true)
        try files.createDirectory(at: album, withIntermediateDirectories: true)
        try generate(["-f", "lavfi", "-i", "color=c=red:s=64x64", "-frames:v", "1", "-update", "1",
                      album.appendingPathComponent("cover.jpg").path])
        for ext in ["mp3", "m4a", "flac"] {
            try generate(["-f", "lavfi", "-i", "sine=duration=1", "-metadata", "artist=Группа",
                          "-metadata", "title=Трек \(ext)", "-metadata", "album=Дебют",
                          album.appendingPathComponent("Трек.\(ext)").path])
        }
        let db = try Library(directory: data)
        let source = try await db.add(music, automatic: true)
        let result = try await db.scan(source.id) { _ in }
        XCTAssertEqual(result.errors, 0)
        let scanned = try await db.snapshot()
        XCTAssertEqual(Set(scanned.tracks.map(\.title)), Set(["Трек mp3", "Трек m4a", "Трек flac"]))
        for track in scanned.tracks {
            XCTAssertEqual(track.album, "Дебют")
            XCTAssertEqual(track.artist, "Группа")
            XCTAssertTrue(files.fileExists(atPath: URL(fileURLWithPath: source.path).appendingPathComponent(track.path).path))
            XCTAssertNotNil(track.artwork)
        }
        try files.moveItem(at: music, to: root.appendingPathComponent("detached"))
        let after = try await db.snapshot()
        XCTAssertEqual(after.sources.first?.online, false)
        XCTAssertEqual(after.tracks, scanned.tracks)
        let art = try XCTUnwrap(after.tracks.first?.artwork)
        XCTAssertTrue(files.fileExists(atPath: data.appendingPathComponent("Artwork").appendingPathComponent(art).path))
    }

    func testCancellationLeavesPreviousScanIntact() async throws {
        let db = try library()
        let source = try await db.add(music, automatic: false)
        try write("song.mp3", "Первый")
        _ = try await db.scan(source.id) { _ in }
        let before = try await db.snapshot()
        try write("new.flac", "Второй")
        let started = expectation(description: "Сканирование началось")
        let slow = try Library(directory: data, reader: { [reader] url, _, image in
            started.fulfill()
            try await Task.sleep(for: .seconds(10))
            return try await reader.read(url, image)
        })
        let scan = Task { try await slow.scan(source.id) { _ in } }
        await fulfillment(of: [started], timeout: 2)
        // The metadata task must not block ongoing playback writes.
        let oldTrack = try XCTUnwrap(before.tracks.first)
        try await slow.record(.init(id: "listen", trackID: oldTrack.id, started: Date(), seconds: 15, repeated: false))
        scan.cancel()
        do {
            _ = try await scan.value
            XCTFail("Cancelled scan should not succeed")
        } catch is CancellationError { }
        let after = try await slow.snapshot()
        XCTAssertEqual(after.tracks, before.tracks)
        XCTAssertEqual(after.sources, before.sources)
        XCTAssertEqual(after.listens.map(\.seconds), [15])
    }

    @MainActor
    func testRadioWaitsForSeedAndHandlesSilentOrFailedAnalysis() async throws {
        let defaults = UserDefaults.standard
        let keys = ["mix.enabled", "mix.paused", "player.normalize"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        for key in keys { defaults.set(key != "mix.paused", forKey: key) }
        let db = try library()
        let source = try await db.add(music, automatic: true)
        for name in ["Seed", "Next", "Silent", "Failed"] { try write(name + ".mp3", name) }
        _ = try await db.scan(source.id) { _ in }
        let state = try await db.snapshot()
        let store = Store(library: db, systemIntegration: false)
        store.catalog = Catalog(state.tracks, [])
        store.sources = state.sources
        store.player.resolve = { _ in nil }
        let items = try await db.indexItems()
        let seed = try XCTUnwrap(state.tracks.first { $0.title == "Seed" })
        let next = try XCTUnwrap(state.tracks.first { $0.title == "Next" })
        let silent = try XCTUnwrap(state.tracks.first { $0.title == "Silent" })
        let failed = try XCTUnwrap(state.tracks.first { $0.title == "Failed" })
        let vector = [Float](repeating: 0.025, count: 1280)
        try await db.save(vector, for: XCTUnwrap(items.first { $0.id == next.id }))
        try await db.save(nil, for: XCTUnwrap(items.first { $0.id == silent.id }))

        // Hold the worker completion until the queue is visible.
        store.pendingAnalysisIDs = [seed.id, failed.id]
        store.radio(seed)
        for _ in 0..<100 where store.analyzingRadioID == nil { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(store.analyzingRadioID, seed.id)
        XCTAssertEqual(store.player.queue.map(\.id), [seed.id])
        try await db.save(vector, for: XCTUnwrap(items.first { $0.id == seed.id }))
        store.finishRecommendationAnalysis(seed.id)
        for _ in 0..<100 where store.player.queue.count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(store.player.queue.map(\.id), [seed.id, next.id])
        XCTAssertNil(store.analyzingRadioID)

        _ = await store.radioSelection(silent, recent: [silent])
        XCTAssertTrue(store.toast?.contains("тишина") == true)
        let request = Task { await store.radioSelection(failed, recent: [failed]) }
        for _ in 0..<100 where store.analyzingRadioID == nil { try await Task.sleep(for: .milliseconds(5)) }
        store.finishRecommendationAnalysis(failed.id)
        _ = await request.value
        XCTAssertTrue(store.toast?.contains("Не удалось") == true)
        XCTAssertNil(store.analyzingRadioID)
        store.paused = true
        _ = await store.radioSelection(failed, recent: [failed])
        XCTAssertTrue(store.toast?.contains("на паузе") == true)
        await store.shutdown()
    }

    @MainActor
    func testHomeAndRadioShareVectorsAcrossHistoryUpdates() async throws {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: "mix.enabled")
        defer { defaults.set(enabled, forKey: "mix.enabled") }
        defaults.set(true, forKey: "mix.enabled")
        let db = try library()
        let source = try await db.add(music, automatic: false)
        try write("a.mp3", "A")
        try write("b.mp3", "B")
        _ = try await db.scan(source.id) { _ in }
        let state = try await db.snapshot()
        let items = try await db.indexItems()
        let a = try XCTUnwrap(items.first), b = try XCTUnwrap(items.dropFirst().first)
        let vector = [Float](repeating: 0.025, count: 1280)
        try await db.save(vector, for: a)
        let store = Store(library: db, systemIntegration: false)
        store.catalog = Catalog(state.tracks)
        store.sources = state.sources
        let revision = store.audioRevision
        let ranker = db.makeRanker()
        let seed = try XCTUnwrap(store.catalog.byID[a.id])
        func radio() async throws -> [String] {
            try await ranker.ranked(.radio(a.id), limit: 24, catalog: store.catalog, sources: state.sources,
                                    history: store.listens, recent: [seed], discover: false).map(\.id)
        }
        let before = try await radio()
        XCTAssertTrue(before.isEmpty)
        let home = try await store.albumVectors()
        let original = try XCTUnwrap(home[a.id])
        func assertReused(_ vectors: [String: [Float]]) throws {
            let current = try XCTUnwrap(vectors[a.id])
            original.withUnsafeBufferPointer { first in
                current.withUnsafeBufferPointer { second in
                    XCTAssertEqual(first.baseAddress, second.baseAddress)
                }
            }
        }
        var play = Listen(id: "first", trackID: a.id, started: .now, seconds: 25, repeated: false)
        store.record(play)
        play.seconds = 30
        store.record(play)
        try assertReused(await store.albumVectors())
        store.record(Listen(id: "second", trackID: b.id, started: .now, seconds: 5, repeated: false))
        try assertReused(await store.albumVectors())
        XCTAssertEqual(store.audioRevision, revision)
        try await db.save(vector, for: b)
        let after = try await radio()
        XCTAssertEqual(after, [b.id])
        let updated = try await store.albumVectors()
        try assertReused(updated)
        XCTAssertEqual(updated[b.id], vector)
        XCTAssertNil(home[b.id])
        try await db.save(nil, for: b)
        let silent = try await radio()
        XCTAssertTrue(silent.isEmpty)
        try await db.resetAudio()
        let reset = try await store.albumVectors()
        XCTAssertTrue(reset.isEmpty)
        let empty = try await radio()
        XCTAssertTrue(empty.isEmpty)
        await store.shutdown()
    }

    func testVectorCacheHandlesConcurrentReadsRescanAndSourceChanges() async throws {
        let db = try library()
        let source = try await db.add(music, automatic: false)
        let file = try write("song.mp3", "Original")
        _ = try await db.scan(source.id) { _ in }
        let items = try await db.indexItems()
        let item = try XCTUnwrap(items.first)
        let vector = [Float](repeating: 0.125, count: 1280)
        try await db.save(vector, for: item)
        async let first = db.recommendationVectors()
        async let second = db.recommendationVectors()
        let (one, two) = try await (first, second)
        let lhs = try XCTUnwrap(one[item.id]), rhs = try XCTUnwrap(two[item.id])
        lhs.withUnsafeBufferPointer { a in
            rhs.withUnsafeBufferPointer { b in XCTAssertEqual(a.baseAddress, b.baseAddress) }
        }
        func check(_ expected: [Float]?) async throws {
            let vectors = try await db.recommendationVectors()
            XCTAssertEqual(vectors[item.id], expected)
        }
        try await db.removeSource(source.id)
        try await check(nil)
        _ = try await db.add(music, automatic: false)
        try await check(vector)
        let parked = root.appendingPathComponent("song.mp3")
        try files.moveItem(at: file, to: parked)
        _ = try await db.scan(source.id) { _ in }
        try await check(nil)
        try files.moveItem(at: parked, to: file)
        _ = try await db.scan(source.id) { _ in }
        try await check(vector)
        try write("song.mp3", "New recording")
        _ = try await db.scan(source.id) { _ in }
        try await db.save(vector, for: item)
        try await check(nil)
        let changed = try await db.indexItems()
        let replacement = [Float](repeating: 0.5, count: 1280)
        try await db.save(replacement, for: XCTUnwrap(changed.first))
        try await check(replacement)
        await db.releaseVectors()
        try await check(replacement)
    }

    func testOriginalHistoryWriterAndIncrementalAudioIndex() async throws {
        let first = try library()
        let source = try await first.add(music, automatic: false)
        try write("song.mp3", "Track")
        _ = try await first.scan(source.id) { _ in }
        let items = try await first.indexItems()
        let item = try XCTUnwrap(items.first)
        let db = try LibrarySQLite(url: data.appendingPathComponent("Library.sqlite"))
        XCTAssertEqual(try db.query("PRAGMA user_version") { $0.integer(0) }, [1])
        try db.execute("""
            INSERT INTO listens(id,track_id,started,seconds,repeated) VALUES(?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET seconds=max(seconds,excluded.seconds), repeated=max(repeated,excluded.repeated)
            """, [.text("old"), .text(item.id), .date(.now), .real(12), .flag(false)])
        let vector = [Float](repeating: 0.125, count: 1280)
        try await first.save(nil, for: item)
        let silent = try await first.indexItems()
        XCTAssertTrue(silent.first?.ready == true)
        XCTAssertTrue(try db.audioVectors().isEmpty)
        try await first.save(vector, for: item)
        try write("cover.jpg", "new cover")
        try write("other.mp3", "Another track")
        _ = try await first.scan(source.id) { _ in }
        let second = try library()
        let state = try await second.snapshot()
        XCTAssertEqual(state.listens.first?.manual, false)
        XCTAssertEqual(state.listens.first?.skipped, false)
        let updated = try await second.indexItems()
        XCTAssertEqual(updated.count, 2)
        XCTAssertEqual(updated.filter(\.ready).map(\.id), [item.id])
        try db.execute("UPDATE embeddings SET version='old'")
        XCTAssertTrue(try db.audioVectors().isEmpty)
        let outdated = try await second.indexItems()
        XCTAssertFalse(outdated.contains(where: \.ready))
    }

    func testLyricsSearchIndexesTagsAndDownloadedText() async throws {
        let db = try library()
        let source = try await db.add(music, automatic: true)
        let file = try write("a.mp3", "Embedded")
        try write("b.mp3", "Downloaded")
        _ = try await db.scan(source.id) { _ in }
        let tracks = try await db.snapshot().tracks
        let embedded = try XCTUnwrap(tracks.first { $0.title == "Embedded" })
        let downloaded = try XCTUnwrap(tracks.first { $0.title == "Downloaded" })
        let initial = try await db.searchLyrics("мне конч")
        XCTAssertEqual(initial, [embedded.id])
        _ = try await db.downloadedLyrics(for: downloaded) { _ in
            DownloadedLyrics(text: "Другая песня", source: "LRCLIB", url: nil)
        }
        let both = try await db.searchLyrics("песн")
        XCTAssertEqual(Set(both), Set([embedded.id, downloaded.id]))
        try await db.clearLyricsCache()
        let afterClear = try await db.searchLyrics("песн")
        XCTAssertEqual(afterClear, [embedded.id])
        try Data("No embedded text".utf8).write(to: file)
        _ = try await db.scan(source.id) { _ in }
        let afterEdit = try await db.searchLyrics("кончить")
        XCTAssertTrue(afterEdit.isEmpty)
    }

    func testLyricsFallbackAndInvalidResponse() throws {
        let plain = Data(#"{"id":7,"instrumental":false,"syncedLyrics":" ","plainLyrics":"Hello"}"#.utf8)
        XCTAssertEqual(try LyricsProvider.decode(plain, status: 200)?.text, "Hello")
        let instrumental = Data(#"{"id":8,"instrumental":true}"#.utf8)
        XCTAssertNil(try LyricsProvider.decode(instrumental, status: 200))
        XCTAssertThrowsError(try LyricsProvider.decode(Data("{}".utf8), status: 200))
    }

    func testLyricsCacheFollowsTagsAndRejectsLateResponses() async throws {
        let library = try library()
        let source = try await library.add(music, automatic: false)
        try write("song.mp3", "Wrong")
        _ = try await library.scan(source.id) { _ in }
        let state = try await library.snapshot()
        let original = try XCTUnwrap(state.tracks.first)
        let sql = try LibrarySQLite(url: data.appendingPathComponent("Library.sqlite"))
        let offline = try await library.downloadedLyrics(for: original, allowRemote: false) { _ in
            XCTFail("Offline lookup must not contact the provider")
            return nil
        }
        XCTAssertNil(offline)
        _ = try await library.downloadedLyrics(for: original) { _ in nil }
        _ = try await library.downloadedLyrics(for: original) { _ in XCTFail(); return nil }

        var corrected = original
        corrected.title = "Correct"
        try sql.execute("UPDATE tracks SET title=? WHERE id=?", [.text(corrected.title), .text(original.id)])
        let hit = DownloadedLyrics(text: "Correct lyrics", source: "LRCLIB", url: nil)
        let result = try await library.downloadedLyrics(for: corrected) { _ in hit }
        XCTAssertEqual(result?.text, hit.text)
        let cachedOffline = try await library.downloadedLyrics(for: corrected, allowRemote: false) { _ in
            XCTFail("Cached lookup must not contact the provider")
            return nil
        }
        XCTAssertEqual(cachedOffline?.text, hit.text)

        var changed = corrected
        changed.album = "New album"
        try sql.execute("UPDATE tracks SET album=? WHERE id=?", [.text(changed.album), .text(changed.id)])
        let late = try await library.downloadedLyrics(for: changed) { _ in
            try sql.execute("UPDATE tracks SET artist=? WHERE id=?", [.text("New artist"), .text(changed.id)])
            return DownloadedLyrics(text: "Stale", source: "LRCLIB", url: nil)
        }
        XCTAssertNil(late)
        changed.artist = "New artist"
        let fresh = try await library.downloadedLyrics(for: changed) { _ in hit }
        XCTAssertEqual(fresh?.text, hit.text)
        changed.artwork = "new cover"
        let same = try await library.downloadedLyrics(for: changed) { _ in XCTFail(); return nil }
        XCTAssertEqual(same?.text, hit.text)
        changed.duration += 10
        XCTAssertNotEqual(changed.lyricsLookupKey, original.lyricsLookupKey)
    }

    func testLyricsMigrationAndCache() async throws {
        let db = try library()
        let source = try await db.add(music, automatic: false)
        try write("song.mp3", "Track")
        _ = try await db.scan(source.id) { _ in }
        let snapshot = try await db.snapshot()
        let track = try XCTUnwrap(snapshot.tracks.first)
        let sql = try LibrarySQLite(url: data.appendingPathComponent("Library.sqlite"))
        try sql.execute("DROP TABLE lyrics")
        try sql.execute("DROP TABLE lyrics_miss")
        let upgraded = try library()
        let json = Data(#"{"id":42,"syncedLyrics":"[00:02.30] Hello","plainLyrics":"Plain","instrumental":false}"#.utf8)
        let hit = try await upgraded.downloadedLyrics(for: track) { _ in
            try LyricsProvider.decode(json, status: 200)
        }
        XCTAssertEqual(hit?.text, "[00:02.30] Hello")
        XCTAssertEqual(hit?.lyrics.lines.first?.text, "Hello")
        XCTAssertEqual(hit?.lyrics.source, "LRCLIB")
        XCTAssertEqual(hit?.lyrics.url?.absoluteString, "https://lrclib.net/api/get/42")
        let reopened = try library()
        let cached = try await reopened.downloadedLyrics(for: track) { _ in XCTFail(); return nil }
        XCTAssertEqual(cached?.text, hit?.text)
        try await reopened.clearLyricsCache()
        do {
            _ = try await reopened.downloadedLyrics(for: track) { _ in try LyricsProvider.decode(Data(), status: 429) }
            XCTFail()
        } catch is URLError {}
        _ = try await reopened.downloadedLyrics(for: track) { _ in try LyricsProvider.decode(Data(), status: 404) }
        _ = try await reopened.downloadedLyrics(for: track) { _ in XCTFail(); return nil }
        try sql.execute("UPDATE lyrics_miss SET tried_at=tried_at-86300")
        _ = try await reopened.downloadedLyrics(for: track) { _ in XCTFail(); return nil }
        try sql.execute("UPDATE lyrics_miss SET tried_at=tried_at-101")
        let retry = try await reopened.downloadedLyrics(for: track) { _ in hit }
        XCTAssertEqual(retry?.text, hit?.text)
    }
}

extension LibraryTests {
    func testLoudnessTargetAndPeakLimit() throws {
        func gain(_ integrated: Double, _ peak: Double) throws -> Double {
            try XCTUnwrap(LoudnessScan.gain(from: "Integrated loudness: I: \(integrated) LUFS True peak: Peak: \(peak) dBFS"))
        }
        XCTAssertEqual(try gain(-8, -1), pow(10.0, -0.3), accuracy: 0.0001)
        XCTAssertEqual(try gain(-20, -12), pow(10.0, 0.3), accuracy: 0.0001)
        XCTAssertEqual(try gain(-25, -2), pow(10.0, 0.05), accuracy: 0.0001)
        XCTAssertEqual(try gain(-70, -.infinity), 1)
        XCTAssertNil(LoudnessScan.gain(from: "invalid"))
    }

    @MainActor
    func testExternalArtworkKeepsBothAudioIndexesAndLegacyGain() async throws {
        guard let tool = AudioTools.url("ffmpeg") else { throw XCTSkip("FFmpeg") }
        let db = try Library(directory: data)
        let source = try await db.add(music, automatic: false)
        let song = music.appendingPathComponent("song.flac")
        let cover = music.appendingPathComponent("cover.jpg")
        func generate(_ input: String, _ url: URL, options: [String] = []) throws {
            let process = Process()
            process.executableURL = tool
            process.arguments = ["-nostdin", "-v", "error", "-y", "-f", "lavfi", "-i", input] + options + [url.path]
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        try generate("sine=duration=1", song)
        _ = try await db.scan(source.id) { _ in }
        let snapshot = try await db.snapshot()
        let track = try XCTUnwrap(snapshot.tracks.first)
        XCTAssertNil(track.artwork)
        let items = try await db.indexItems()
        let item = try XCTUnwrap(items.first)
        let vector = [Float](repeating: 0.025, count: 1280)
        try await db.save(vector, for: item)
        let plan = try await db.analysisPlan(loudness: true, recommendations: false)
        let result = try await plan.analyze(track, source, 0)
        let gain = try XCTUnwrap(result.gain)
        func checkIndexes(_ library: Library) async throws {
            let current = try await library.analysisPlan(loudness: true, recommendations: true)
            XCTAssertTrue(current.loudnessIDs.isEmpty)
            XCTAssertTrue(current.recommendationIDs.isEmpty)
            XCTAssertEqual(current.gains[track.id], gain)
            let vectors = try await library.recommendationVectors()
            XCTAssertEqual(vectors[track.id], vector)
        }
        try await checkIndexes(db)
        let store = Store(library: db, systemIntegration: false)
        store.catalog = Catalog(snapshot.tracks)
        store.sources = snapshot.sources
        store.player.enqueue(track)
        store.player.enqueue(track)
        let position = store.player.index
        func changeCover(_ color: String?) async throws -> String? {
            if let color {
                try generate("color=c=\(color):s=64x64", cover, options: ["-frames:v", "1", "-update", "1"])
            } else {
                try files.removeItem(at: cover)
            }
            let scan = try await db.scan(source.id) { _ in }
            XCTAssertEqual(scan.changedIDs, [track.id])
            XCTAssertFalse(scan.audioChanged)
            try await checkIndexes(db)
            let updated = try await db.snapshot()
            let artwork = updated.tracks.first?.artwork
            try await store.applyScan(scan, sourceID: source.id)
            XCTAssertEqual(store.catalog.byID[track.id]?.artwork, artwork)
            XCTAssertEqual(store.player.queue.map(\.artwork), [artwork, artwork])
            XCTAssertEqual(store.player.index, position)
            return artwork
        }
        let red = try await changeCover("red")
        XCTAssertNotNil(red)
        // Older versions saved the picture identity, timestamps and name after the audio stamp.
        let sqlite = try LibrarySQLite(url: data.appendingPathComponent("Library.sqlite"))
        try sqlite.execute("""
            UPDATE loudness SET stamp=(SELECT identity || ':' || signature FROM tracks WHERE id=track_id)
            """)
        let entries = try await db.loudnessEntries()
        let pending = try XCTUnwrap(entries.first)
        XCTAssertEqual(pending.stamp, item.stamp)
        XCTAssertEqual(pending.gain, gain)
        let blue = try await changeCover("blue")
        XCTAssertNotNil(blue)
        XCTAssertNotEqual(red, blue)
        try await checkIndexes(Library(directory: data))
        let removed = try await changeCover(nil)
        XCTAssertNil(removed)
        await store.shutdown()
        let saved = try await db.saveGain(gain, for: pending)
        XCTAssertEqual(saved, gain)
        try generate("sine=duration=2", song)
        let replacement = try await db.scan(source.id) { _ in }
        XCTAssertTrue(replacement.audioChanged)
        let changed = try await db.analysisPlan(loudness: true, recommendations: true)
        XCTAssertEqual(changed.loudnessIDs, [track.id])
        XCTAssertEqual(changed.recommendationIDs, [track.id])
        let stale = try await db.saveGain(gain, for: pending)
        XCTAssertNil(stale)
    }

    func testLoudnessPersistenceAndReplacement() async throws {
        guard let tool = AudioTools.url("ffmpeg") else { throw XCTSkip("FFmpeg") }
        let db = try Library(directory: data)
        let source = try await db.add(music, automatic: false)
        let url = music.appendingPathComponent("tone.wav")
        func generate(_ seconds: Int) throws {
            let process = Process()
            process.executableURL = tool
            process.arguments = ["-v", "error", "-y", "-f", "lavfi", "-i", "sine=duration=\(seconds)", url.path]
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0)
        }
        try generate(1)
        _ = try await db.scan(source.id) { _ in }
        let entries = try await db.loudnessEntries()
        let entry = try XCTUnwrap(entries.first)
        XCTAssertNil(entry.gain)
        let snapshot = try await db.snapshot()
        let track = try XCTUnwrap(snapshot.tracks.first)
        let plan = try await db.analysisPlan(loudness: true, recommendations: false)
        XCTAssertTrue(plan.recommendationIDs.isEmpty)
        let measured = try await plan.analyze(track, source, 0)
        XCTAssertFalse(measured.indexed)
        let gain = try XCTUnwrap(measured.gain)
        XCTAssertGreaterThan(gain, 1)
        let audio = try PlayerDecoder().open(url, gain: gain)
        XCTAssertEqual(audio.preamp, gain)
        let saved = try await Library(directory: data).loudnessEntries()
        XCTAssertEqual(saved.first?.gain, gain)
        try generate(2)
        _ = try await db.scan(source.id) { _ in }
        let stale = try await db.saveGain(gain, for: entry)
        XCTAssertNil(stale)
        let updated = try await db.loudnessEntries()
        XCTAssertEqual(updated.count, 1)
        XCTAssertNil(updated.first?.gain)
    }
}
