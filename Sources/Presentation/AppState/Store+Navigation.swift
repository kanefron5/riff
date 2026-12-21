import RiffDomain
import SwiftUI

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

    package func go(_ destination: Page) {
        let destination = resolved(destination)
        showingLyrics = false
        guard destination != page else { return }
        back.append(page)
        if back.count > 150 { back.removeFirst() }
        forward.removeAll()
        page = destination
    }
    package func goBack() {
        if showingLyrics { showingLyrics = false; return }
        if let p = back.popLast() { forward.append(page); page = resolved(p) }
    }
    package func goForward() {
        if let p = forward.popLast() {
            showingLyrics = false
            back.append(page)
            page = resolved(p)
        }
    }
    package func focusSearch() { searchFocus += 1 }
    package func show(_ p: Panel) {
        showingLyrics = false
        withAnimation(.easeOut(duration: 0.18)) { panel = panel == p ? nil : p }
    }

    package func removeFromNavigation(_ destination: Page) {
        if page == destination { go(.home) }
        back.removeAll { $0 == destination }
        forward.removeAll { $0 == destination }
    }
}
