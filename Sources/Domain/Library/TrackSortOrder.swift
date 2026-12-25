import RiffvelioLocalization
import Foundation

package enum TrackSortOrder: String, CaseIterable {
    package var title: String {
        switch self {
        case .original: return L("default")
        case .title: return L("by.title")
        case .artist: return L("by.artist")
        case .album: return L("by.album")
        case .duration: return L("by.duration")
        case .added: return L("by.date.added")
        }
    }

    case original
    case title
    case artist
    case album
    case duration
    case added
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

