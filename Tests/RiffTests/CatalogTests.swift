import Foundation
import XCTest
@testable import Riff

final class CatalogTests: XCTestCase {
    private func song(_ i: Int, by artist: String) -> Track {
        Track(id: String(i), sourceID: "source", path: "rock/track\(i).flac", title: "Трек \(i)",
              artist: artist, album: "В пути", albumArtist: "Полюс", genre: "Рок", year: 2025,
              disc: i > 5 ? 2 : 1, number: i > 5 ? i-5 : i, duration: 190, artwork: nil,
              added: Date(timeIntervalSince1970: Double(i)), liked: nil)
    }

    func testCollectionArtworkAndPlaybackOrder() {
        let tracks = [nil, "a", "a", "b", "c", "d", "e"].enumerated().map { index, key in
            var track = song(index, by: "Полюс")
            track.artwork = key
            return track
        }
        let list = Playlist(id: "p", name: "Mix", trackIDs: tracks.map(\.id))
        let catalog = Catalog(tracks, [list])
        XCTAssertEqual(catalog.artworkKeys(for: .playlist(list.id)), ["a", "b", "c", "d"])
        var stats = HistoryStats([])
        stats.topIDs = ["3", "missing", "1"]
        XCTAssertEqual(catalog.playbackItems(.replays, stats: stats).map(\.id), ["3", "1"])
        XCTAssertEqual(catalog.playbackItems(.playlist(list.id), stats: stats).map(\.id), list.trackIDs)
    }

    func testArtistPreviewAndFilters() {
        var tracks = (1...7).map { song($0, by: "Полюс") }
        tracks[0].genre = "Джаз"
        func content(_ genre: String?, _ filter: String = "") -> CollectionContent {
            CollectionContent(items: tracks, page: .artist("Полюс"), genre: genre, filter: filter, sort: .added)
        }
        let rock = content("Рок")
        XCTAssertEqual(rock.genres, ["Джаз", "Рок"])
        XCTAssertEqual(rock.previewCount, 5)
        XCTAssertEqual(rock.shown.map(\.id), ["7", "6", "5", "4", "3", "2"])
        XCTAssertEqual(rock.duration, 7 * 190)
        XCTAssertFalse(content("Джаз").collapsible)
        XCTAssertFalse(content(nil, "полюс").collapsible)
        XCTAssertEqual(content("Рок", "2 Полюс").shown.map(\.id), ["2"])
        XCTAssertTrue(content("Джаз", "2 Полюс").shown.isEmpty)
        XCTAssertFalse(CollectionContent(items: tracks, page: .tracks, genre: nil, filter: "", sort: .original).collapsible)
    }

    func testSearchLinksKeepCategoryOrderAndLimit() {
        let tracks = (1...7).map { song($0, by: "Маяк \($0)") }
        let lists = (1...6).map { Playlist(id: String($0), name: "Маяк \($0)", trackIDs: []) }
        var catalog = Catalog(tracks, lists)
        catalog.albumArtistsOnly = false
        let links = catalog.searchLinks("  маяк ")
        XCTAssertEqual(links, catalog.artistNames.prefix(5).map(Page.artist) + lists.prefix(5).map { Page.playlist($0.id) })
        XCTAssertEqual(catalog.searchLinks("пути"), catalog.albumKeys.map(Page.album))
        XCTAssertTrue(catalog.searchLinks("  ").isEmpty)
    }

    func testEveryArtistTrackAndCrossFieldSearch() {
        let tracks = (1...24).map { song($0, by: $0 % 2 == 0 ? "Полюс" : "Маяки feat. Полюс") }
        let catalog = Catalog(tracks)
        XCTAssertEqual(catalog.items(.artist("Полюс")).count, 24)
        XCTAssertEqual(catalog.items(.artist("Маяки")).count, 12)
        XCTAssertEqual(catalog.matches("маяки ПУТИ 23").map(\.id), ["23"])
        XCTAssertEqual(song(1, by: "AC/DC").artists, ["AC/DC"])
        XCTAssertEqual(catalog.albumKeys.count, 1)
        XCTAssertEqual(catalog.items(.album(tracks[0].albumKey)).map(\.id), tracks.map(\.id))
    }

    func testArtistAlbumsIncludeHiddenTracksOnceAndSortNewestFirst() {
        let tracks = (1...6).map { song($0, by: "Маяки") }
        var guest = song(7, by: "Гость feat. Маяки")
        guest.albumArtist = "Гость"
        guest.year = 2026
        var catalog = Catalog(tracks + [guest])
        XCTAssertEqual(catalog.albumsForArtist("Маяки"), [.album(guest.albumKey), .album(tracks[0].albumKey)])
        catalog.albumArtistsOnly = true
        XCTAssertEqual(catalog.albumsForArtist("Полюс"), [.album(tracks[0].albumKey)])
        XCTAssertEqual(catalog.albumsForArtist("Гость"), [.album(guest.albumKey)])
    }

    func testAlbumArtistGrouping() {
        let duet = song(1, by: "Маяки feat. Гость")
        var single = song(2, by: "Маяки feat. Полюс")
        single.albumArtist = "  "
        var catalog = Catalog([duet, single])
        let original = catalog.artistNames
        XCTAssertTrue(original.contains("Гость"))
        catalog.albumArtistsOnly = true
        XCTAssertEqual(catalog.artistNames, ["Маяки", "Полюс"])
        XCTAssertEqual(catalog.items(.artist("Полюс")).map(\.id), ["1"])
        XCTAssertEqual(catalog.items(.artist("Маяки")).map(\.id), ["2"])
        XCTAssertEqual(catalog.items(.artist("Гость")).map(\.id), ["1"])
        XCTAssertEqual(catalog.matches("Гость").map(\.id), ["1"])
        catalog.albumArtistsOnly = false
        XCTAssertEqual(catalog.artistNames, original)
        XCTAssertEqual(catalog.items(.artist("Маяки")).count, 2)
    }

    func testStatsDistinguishTotalListensFromRepeatStarts() {
        let now = Date()
        let stats = HistoryStats([
            Listen(id: "3", trackID: "A", started: now, seconds: 4.5, repeated: true),
            Listen(id: "2", trackID: "A", started: now, seconds: 80, repeated: false),
            Listen(id: "1", trackID: "B", started: now, seconds: 3600, repeated: false)
        ])
        XCTAssertEqual(stats.topIDs, ["A"])
        XCTAssertEqual(stats.loops, 1)
        XCTAssertEqual(stats.totalSeconds, 3684.5)
        XCTAssertEqual(stats.perTrack["A"]?.times, 2)
        XCTAssertEqual(stats.perTrack["A"]?.seconds, 84.5)
        XCTAssertEqual(durationText(stats.totalSeconds), "1 ч. 1 мин.")
        XCTAssertEqual(trackCount(111), "111 треков")
        XCTAssertEqual(trackCount(121), "121 трек")
    }
}
