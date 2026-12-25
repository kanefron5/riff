import Foundation
import Observation
import RiffvelioDomain

@Observable @MainActor
package final class NavigationEntry: Identifiable {
    package let id = UUID()
    package var page: Page
    package var genre: String?
    package var sort = TrackSortOrder.original
    package var filter = ""
    package var searching = false
    package var expanded = false
    package var searchQuery = ""
    package var settingsQuery = ""
    package var settingsSearching = false
    package var profileDays = 0
    // Scroll updates do not need to invalidate the entire navigation hierarchy.
    @ObservationIgnored package var scroll = NavigationScroll()
    @ObservationIgnored package var horizontalOffsets: [String: CGFloat] = [:]

    package init(_ page: Page) { self.page = page }
}

package struct NavigationScroll: Equatable {
    package var offset: CGFloat = 0
    package var trackID: String?
    package var row: Int?
    package struct Neighbor: Equatable {
        package let id: String
        package let distance: Int
        package init(id: String, distance: Int) { self.id = id; self.distance = distance }
    }
    package var neighbors: [Neighbor] = []
    package init() {}

    package func restoredOffset(ids: [String], rowHeight: CGFloat = 56) -> CGFloat {
        guard let row, let trackID else { return max(0, offset) }
        guard !ids.isEmpty else { return 0 }
        if let index = ids.firstIndex(of: trackID) {
            return max(0, offset + CGFloat(index - row) * rowHeight)
        }
        for neighbor in neighbors {
            if let index = ids.firstIndex(of: neighbor.id) {
                return max(0, offset + CGFloat(index - row - neighbor.distance) * rowHeight)
            }
        }
        return max(0, offset + CGFloat(min(row, ids.count - 1) - row) * rowHeight)
    }
}
