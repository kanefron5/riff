import Foundation

package enum TrackSortOrder: String, CaseIterable {
    case original = "По умолчанию"
    case title = "По названию"
    case artist = "По исполнителю"
    case album = "По альбому"
    case duration = "По длительности"
    case added = "По дате добавления"
    package func sort(_ input: [Track]) -> [Track] {
        switch self {
        case .original: return input
        case .title: return input.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: return input.sorted { $0.artist.localizedStandardCompare($1.artist) == .orderedAscending }
        case .album: return input.sorted { a,b in
            a.albumKey == b.albumKey ? Track.albumOrder(a,b) : a.album.localizedStandardCompare(b.album) == .orderedAscending
        }
        case .duration: return input.sorted { $0.duration < $1.duration }
        case .added: return input.sorted { $0.added > $1.added }
        }
    }
}

