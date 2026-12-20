import SwiftUI

enum Panel { case queue, nowPlaying }
enum Dialog: Identifiable {
    case newPlaylist([String]), rename(Playlist), delete(Playlist), remove(Source)
    var id: String {
        switch self {
        case .newPlaylist: return "new"
        case .rename(let list): return "rename" + list.id
        case .delete(let list): return "delete" + list.id
        case .remove(let source): return "remove" + source.id
        }
    }
}

extension Store {
    func go(_ destination: Page) {
        showingLyrics = false
        guard destination != page else { return }
        back.append(page)
        if back.count > 150 { back.removeFirst() }
        forward.removeAll()
        page = destination
    }
    func goBack() {
        if showingLyrics { showingLyrics = false; return }
        if let p = back.popLast() { forward.append(page); page = p }
    }
    func goForward() {
        if let p = forward.popLast() {
            showingLyrics = false
            back.append(page)
            page = p
        }
    }
    func focusSearch() { searchFocus += 1 }
    func show(_ p: Panel) {
        showingLyrics = false
        withAnimation(.easeOut(duration: 0.18)) { panel = panel == p ? nil : p }
    }

    func removeFromNavigation(_ destination: Page) {
        if page == destination { go(.home) }
        back.removeAll { $0 == destination }
        forward.removeAll { $0 == destination }
    }
}
