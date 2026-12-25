import RiffvelioDiagnostics
import RiffvelioDomain
import SwiftUI

extension Page {
    var diagnosticRoute: DiagnosticRoute {
        switch self {
        case .home: .home
        case .tracks: .tracks
        case .artists: .artists
        case .albums: .albums
        case .playlists: .playlists
        case .favorites: .favorites
        case .replays: .replays
        case .history: .history
        case .profile: .profile
        case .settings: .settings
        case .developerSettings: .developerSettings
        case .search: .search
        case .releaseNews: .releaseNews
        case .artist: .artist
        case .album: .album
        case .playlist: .playlist
        }
    }
}

package enum Panel { case queue, nowPlaying }
package enum Dialog: Identifiable {
    case newPlaylist([String]), rename(Playlist), delete(Playlist), remove(Source)
    package var id: String {
        switch self {
        case .newPlaylist: return "new"
        case .rename(let list): return "rename" + list.id
        case .delete(let list): return "delete" + list.id
        case .remove(let source): return "remove" + source.id
        }
    }
}

extension Store {
    package var profileDestination: Page { resolved(.profile) }

    private func resolved(_ page: Page) -> Page {
        page == .profile && !recommendations ? .history : page
    }

    private func activate(_ entry: NavigationEntry) {
        entry.page = resolved(entry.page)
        Diagnostics.shared.log(.info, .navigationChanged, fromRoute: page.diagnosticRoute, toRoute: entry.page.diagnosticRoute)
        navigation = entry
        if entry.page == .search { query = entry.searchQuery }
    }

    package func go(_ destination: Page) {
        let destination = resolved(destination)
        showingLyrics = false
        guard destination != page else { return }
        back.append(navigation)
        if back.count > 150 { back.removeFirst() }
        forward.removeAll()
        let entry = NavigationEntry(destination)
        if destination == .search { entry.searchQuery = query }
        activate(entry)
    }
    package func goBack() {
        if showingLyrics { showingLyrics = false; return }
        if let entry = back.popLast() { forward.append(navigation); activate(entry) }
    }
    package func goForward() {
        if let entry = forward.popLast() {
            showingLyrics = false
            back.append(navigation)
            activate(entry)
        }
    }
    package func focusSearch() { searchFocus += 1 }
    package func show(_ p: Panel) {
        showingLyrics = false
        withAnimation(.easeOut(duration: 0.18)) { panel = panel == p ? nil : p }
    }

    package func removeFromNavigation(_ destination: Page) {
        if page == destination { go(.home) }
        back.removeAll { $0.page == destination }
        forward.removeAll { $0.page == destination }
    }
}
