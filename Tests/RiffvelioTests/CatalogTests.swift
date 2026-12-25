import MusicUI
import Foundation
import HomeFeature
import RiffvelioData
import SwiftUI
import XCTest
@testable import AppState
@testable import CollectionFeature
@testable import RiffvelioDomain
@testable import SearchFeature

final class CatalogTests: XCTestCase {
    private func song(_ i: Int, by artist: String) -> Track {
        Track(id: String(i), sourceID: "source", path: "rock/track\(i).flac", title: "Трек \(i)",
              artist: artist, album: "В пути", albumArtist: "Полюс", genre: "Рок", year: 2025,
              disc: i > 5 ? 2 : 1, number: i > 5 ? i-5 : i, duration: 190, artwork: nil,
              added: Date(timeIntervalSince1970: Double(i)), liked: nil)
    }

    @MainActor
    func testHomeScrollKeepsContentHeightAndOffset() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(library: Library(directory: directory), systemIntegration: false)
        store.catalog = Catalog((1...12).map { index in
            var track = song(index, by: "Artist \(index)")
            track.album = "Album \(index)"
            return track
        })
        func verticalScroll(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView, scroll.documentView?.frame.height ?? 0 > 500 { return scroll }
            for child in view.subviews {
                if let scroll = verticalScroll(child) { return scroll }
            }
            return nil
        }
        func carousels(_ view: NSView) -> [NSScrollView] {
            if let scroll = view as? NSScrollView, scroll.documentView?.frame.width ?? 0 > 1000 {
                return [scroll]
            }
            return view.subviews.flatMap(carousels)
        }
        for width: CGFloat in [649, 940] {
            let root = Discover(entry: store.navigation).environment(store).frame(width: width, height: 500)
            let host = NSHostingView(rootView: root)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 500),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let scroll = try XCTUnwrap(verticalScroll(host))
            let document = try XCTUnwrap(scroll.documentView)
            let rows = carousels(document)
            XCTAssertEqual(rows.count, 2)
            for row in rows {
                let content = try XCTUnwrap(row.documentView)
                let end = content.frame.width - row.contentView.bounds.width
                content.scroll(NSPoint(x: end, y: 0))
                host.layoutSubtreeIfNeeded()
                XCTAssertEqual(row.contentView.bounds.minX, end, accuracy: 1)
                XCTAssertEqual(scroll.contentView.bounds.minY, 0, accuracy: 1)
            }
            let height = document.frame.height
            let end = height - scroll.contentView.bounds.height
            XCTAssertGreaterThan(end, 100)
            for fraction: CGFloat in [0.1, 0.6, 1, 0.8, 0.3, 0] {
                document.scroll(NSPoint(x: 0, y: end * fraction))
                host.layoutSubtreeIfNeeded()
                XCTAssertEqual(document.frame.height, height, accuracy: 1)
                XCTAssertEqual(scroll.contentView.bounds.minY, end * fraction, accuracy: 1)
            }
        }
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

    func testSidebarFilteringAndDiscoveryOrder() {
        let lists = [Playlist(id: "z", name: "Mix 12", trackIDs: []),
                     Playlist(id: "a", name: "Mix 2", trackIDs: [])]
        let catalog = Catalog([song(1, by: "Полюс")], lists)
        let playlists = [Page.playlist("z"), .playlist("a")]
        XCTAssertEqual(catalog.sidebarPages(filter: .playlists, query: "", sortByName: false, hasHistory: false),
                       [.favorites, .tracks] + playlists)
        XCTAssertEqual(catalog.sidebarPages(filter: .playlists, query: "", sortByName: false, hasHistory: true),
                       [.favorites, .tracks] + playlists + [.replays])
        XCTAssertEqual(catalog.sidebarPages(filter: nil, query: "MIX", sortByName: true, hasHistory: true),
                       [.playlist("a"), .playlist("z")])
        XCTAssertEqual(catalog.discoveryPages(for: .playlists), [.favorites, .replays] + playlists)
        XCTAssertEqual(catalog.sidebarPages(filter: .albums, query: "", sortByName: false, hasHistory: true),
                       catalog.discoveryPages(for: .albums))
    }

    func testHomeShortcuts() {
        XCTAssertEqual(Catalog().homeShortcuts(recentTrackID: nil), [.favorites, .tracks, .history, .settings])
        let track = song(1, by: "Полюс")
        let small = Catalog([track])
        XCTAssertEqual(small.homeShortcuts(recentTrackID: track.id),
                       [.album(track.albumKey), .favorites, .artist("Полюс"), .tracks, .replays])
        let lists = (1...5).map { Playlist(id: String($0), name: "Mix", trackIDs: []) }
        var many = Catalog((1...8).map { song($0, by: "Группа \($0)") }, lists)
        many.albumArtistsOnly = false
        let links = many.homeShortcuts(recentTrackID: "1")
        XCTAssertEqual(links.count, 8)
        XCTAssertEqual(Set(links).count, 8)
        XCTAssertEqual(links.compactMap(\.playlistID), ["1", "2", "3"])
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
        let events = [
            Listen(id: "3", trackID: "A", started: now, seconds: 4.5, repeated: true),
            Listen(id: "2", trackID: "A", started: now, seconds: 80, repeated: false),
            Listen(id: "1", trackID: "B", started: now, seconds: 3600, repeated: false)
        ]
        let stats = HistoryStats(events)
        let count = HistoryStats.count(for: "A", in: events)
        XCTAssertEqual(count.times, 2)
        XCTAssertEqual(count.seconds, 84.5)
        XCTAssertEqual(count.loops, 1)
        XCTAssertEqual(HistoryStats.count(for: "missing", in: events).times, 0)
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

extension CatalogTests {
    @MainActor
    func testCarouselScrollsToLastAlbum() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(library: Library(directory: directory), systemIntegration: false)
        store.catalog = Catalog((1...10).map { index in
            var track = song(index, by: "Artist \(index)")
            track.album = "Album \(index)"
            return track
        })
        func horizontalScroll(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView, scroll.documentView?.frame.width ?? 0 > 1000 { return scroll }
            return view.subviews.lazy.compactMap(horizontalScroll).first
        }
        for width: CGFloat in [560, 940] {
            let root = CatalogGrid(pages: store.catalog.albumKeys.map(Page.album), width: width, layout: .carousel)
                .environment(store).frame(width: width, height: 300)
            let host = NSHostingView(rootView: root)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 300),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let scroll = try XCTUnwrap(horizontalScroll(host))
            let document = try XCTUnwrap(scroll.documentView)
            let end = document.frame.width - scroll.contentView.bounds.width
            XCTAssertGreaterThan(end, 500)
            document.scroll(NSPoint(x: end, y: 0))
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(scroll.contentView.bounds.minX, end, accuracy: 1)
        }
    }
}
