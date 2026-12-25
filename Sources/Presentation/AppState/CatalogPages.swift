import Foundation
import RiffvelioDomain

extension Catalog {
    package func sidebarPages(filter: Page?, query: String, sortByName: Bool, hasHistory: Bool) -> [Page] {
        var entries = [Page]()
        if filter == nil || filter == .playlists {
            entries += [.favorites, .tracks] + playlists.map { .playlist($0.id) }
            if hasHistory { entries.append(.replays) }
        }
        if filter == nil || filter == .artists { entries += artistNames.map { .artist($0) } }
        if filter == nil || filter == .albums { entries += albumKeys.map { .album($0) } }
        if !query.isEmpty { entries = entries.filter { title($0).localizedStandardContains(query) } }
        if sortByName {
            entries.sort { title($0).localizedStandardCompare(title($1)) == .orderedAscending }
        }
        return entries
    }

    package func homeShortcuts(recentTrackID: String?) -> [Page] {
        var list = [Page]()
        func append(_ page: Page) { if !list.contains(page) { list.append(page) } }
        if let recentTrackID, let t = byID[recentTrackID] { append(.album(t.albumKey)) }
        append(.favorites)
        for p in playlists.prefix(3) { append(.playlist(p.id)) }
        if tracks.isEmpty { append(.tracks); append(.history); append(.settings) }
        for i in 0..<4 {
            if i < albumKeys.count { append(.album(albumKeys[i])) }
            if i < artistNames.count { append(.artist(artistNames[i])) }
        }
        append(.tracks)
        if recentTrackID != nil { append(.replays) }
        return Array(list.prefix(8))
    }

    package func discoveryPages(for page: Page) -> [Page] {
        switch page {
        case .artists: return artistNames.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { .artist($0) }
        case .albums: return albumKeys.map { .album($0) }
        default: return [.favorites, .replays] + playlists.map { .playlist($0.id) }
        }
    }
}
