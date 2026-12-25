import Foundation
import RiffvelioDomain
import AppState
import RiffvelioData
import XCTest
@testable import CollectionFeature
@testable import HistoryFeature
@testable import SearchFeature
@testable import SettingsFeature

final class ViewModelTests: XCTestCase {
    private let track = Track(id: "1", sourceID: "s", path: "song", title: "Song", artist: "Band",
                              album: "Record", albumArtist: "", genre: "Jazz", year: 2020, disc: 1,
                              number: 1, duration: 80, artwork: nil, added: .distantPast, liked: nil)

    @MainActor
    func testCollectionFilterInvalidatesCachedRows() {
        let model = CollectionViewModel()
        let catalog = Catalog([track])
        func displayed() -> [Track] {
            model.content(page: .tracks, catalog: catalog, history: [], historyRevision: catalog.revision,
                          search: [], revision: catalog.revision).2.shown
        }
        XCTAssertEqual(displayed(), [track])
        model.genre = "Rock"
        XCTAssertEqual(displayed(), [track])
        model.genre = nil
        model.filter = "missing"
        XCTAssertTrue(displayed().isEmpty)
        model.filter = "band"
        XCTAssertEqual(displayed(), [track])
    }

    @MainActor
    func testSearchDropsMissingGenreAndKeepsResetForSingleActiveGenre() {
        var rock = track
        rock.id = "2"
        rock.genre = "Rock"
        let model = CollectionViewModel()
        let catalog = Catalog([rock, track])
        func results(_ tracks: [Track]) -> CollectionContent {
            model.content(page: .search, catalog: catalog, history: [], historyRevision: catalog.revision,
                          search: tracks, revision: UUID()).2
        }
        model.genre = "Rock"
        XCTAssertEqual(results([rock, track]).shown, [rock])
        let onlyRock = results([rock])
        XCTAssertEqual(onlyRock.activeGenre, "Rock")
        XCTAssertTrue(onlyRock.showsGenres)
        let jazz = results([track])
        XCTAssertNil(jazz.activeGenre)
        XCTAssertEqual(jazz.shown, [track])
        XCTAssertFalse(jazz.showsGenres)
        XCTAssertNil(results([]).activeGenre)
    }

    @MainActor
    func testFavoritesRemainVisibleWhenLastSongOfGenreIsUnliked() {
        var jazz = track
        jazz.liked = .now
        var rock = jazz
        rock.id = "2"
        rock.genre = "Rock"
        let model = CollectionViewModel()
        model.genre = "Rock"
        func favorites() -> CollectionContent {
            let catalog = Catalog([jazz, rock])
            return model.content(page: .favorites, catalog: catalog, history: [], historyRevision: catalog.revision,
                                 search: [], revision: catalog.revision).2
        }
        XCTAssertEqual(favorites().shown, [rock])
        rock.liked = nil
        let remaining = favorites()
        XCTAssertNil(remaining.activeGenre)
        XCTAssertEqual(remaining.shown, [jazz])
    }

    @MainActor
    func testListeningProgressKeepsCollectionLayout() async {
        let catalog = Catalog([track])
        let model = CollectionViewModel()
        var listen = Listen(id: "listen", trackID: track.id, started: .now, seconds: 5, repeated: false)
        await model.update(page: .artist(track.artist), catalog: catalog, history: [listen],
                           historyRevision: UUID(), search: [], revision: catalog.revision)
        let layout = model.layoutID
        listen.seconds = 10
        await model.update(page: .artist(track.artist), catalog: catalog, history: [listen],
                           historyRevision: UUID(), search: [], revision: catalog.revision)
        XCTAssertEqual(model.layoutID, layout)
        let second = Listen(id: "second", trackID: track.id, started: .now, seconds: 1, repeated: false)
        await model.update(page: .artist(track.artist), catalog: catalog, history: [second, listen],
                           historyRevision: UUID(), search: [], revision: catalog.revision)
        XCTAssertNotEqual(model.layoutID, layout)
    }

    @MainActor
    func testLatestCollectionAndSearchRequestsWin() async {
        var path = track
        path.id = "2"
        path.path = "Музыка/Рок.flac"
        let catalog = Catalog([track, path])
        XCTAssertEqual(catalog.matches("Рок.flac Band").map(\.id), ["2"])
        let model = CollectionViewModel()
        model.filter = "missing"
        let old = Task {
            await model.update(page: .tracks, catalog: catalog, history: [], historyRevision: catalog.revision,
                               search: [], revision: catalog.revision)
        }
        await Task.yield()
        old.cancel()
        model.filter = "Band"
        await model.update(page: .tracks, catalog: catalog, history: [], historyRevision: catalog.revision,
                           search: [], revision: catalog.revision)
        await old.value
        XCTAssertEqual(Set(model.snapshot?.2.shown.map(\.id) ?? []), ["1", "2"])
    }

    func testHistoryRangeMovesAtMidnight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let event = Listen(id: "a", trackID: track.id, started: Date(timeIntervalSince1970: 0),
                           seconds: 30, repeated: false)
        let catalog = Catalog([track])
        func count(_ seconds: TimeInterval) -> Int {
            HistoryViewModel(history: [event], catalog: catalog, days: 7,
                             now: Date(timeIntervalSince1970: seconds), calendar: calendar).count
        }
        XCTAssertEqual(count(7 * 86400 - 1), 1)
        XCTAssertEqual(count(7 * 86400), 0)
    }

    func testClosingSettingsSearchRestoresSections() {
        let model = SettingsViewModel()
        model.toggleSearch()
        model.query = "LRCLIB"
        XCTAssertEqual(model.sections(sources: []), [.online, .storage])
        model.closeSearch()
        XCTAssertFalse(model.searching)
        XCTAssertEqual(model.sections(sources: []), SettingsSection.allCases)
    }

    func testGeniusTranslatedTitlesMatchWithoutMixingVersions() {
        let song = Track(id: "b", sourceID: "s", path: "b", title: "Батареи", artist: "Нервы",
                         album: "Всё что вокруг", albumArtist: "", genre: "", year: 0, disc: 1,
                         number: 1, duration: 80, artwork: nil, added: .distantPast, liked: nil)
        let catalog = Catalog([song])
        XCTAssertEqual(catalog.matchLyricHits([LyricSearchHit(title: "Батареи (Batteries)", artist: "Нервы (Nervy)")]), [song])
        XCTAssertTrue(catalog.matchLyricHits([LyricSearchHit(title: "Батареи (Live version)", artist: "Нервы")]).isEmpty)
    }

    @MainActor func testCancelledSearchPreservesLastResult() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = Store(library: try Library(directory: directory), systemIntegration: false)
        let model = SearchViewModel()
        let catalog = Catalog([track])
        await model.search("Song", catalog: catalog, store: store)
        let revision = model.revision
        let request = Task { await model.search("missing", catalog: catalog, store: store) }
        request.cancel()
        await request.value
        XCTAssertEqual(model.results, [track])
        XCTAssertEqual(model.revision, revision)
        XCTAssertFalse(model.loading)
    }
}
