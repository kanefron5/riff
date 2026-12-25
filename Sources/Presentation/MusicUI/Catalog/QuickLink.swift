import AppState
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct ShortcutTintKey: PreferenceKey {
    package static let defaultValue: Color? = nil
    package static func reduce(value: inout Color?, nextValue: () -> Color?) {
        value = value ?? nextValue()
    }
}

package struct QuickLink: View {
    package init(page: Page, home: Bool = false) { self.page = page; self.home = home }
    @Environment(Store.self) var store
    let page: Page
    var home = false
    @Environment(HomeScroll.self) private var scrolling: HomeScroll?
    @State private var pointerInside = false
    private var hovered: Bool { pointerInside && scrolling?.active != true }
    @State private var artworkTint: Color?

    private var tint: Color {
        switch page {
        case .favorites: return Color(hex: 0x49378c)
        case .tracks: return Color(hex: 0x155f52)
        case .replays: return Color(hex: 0x702c46)
        case .history: return Color(hex: 0x713b24)
        case .settings: return Color(hex: 0x394764)
        default: return artworkTint ?? Color(hex: 0x414141)
        }
    }

    package var body: some View {
        let key = home && (page.isAlbum || page.isArtist || page.playlistID != nil)
            ? store.catalog.items(page).first(where: { $0.artwork != nil })?.artwork : nil
        Button { store.go(page) } label: {
            HStack(spacing: 8) {
                Cover(page: page, size: 48, square: home)
                    .shadow(color: .black.opacity(0.28), radius: 8, x: 4)
                Text(store.catalog.title(page)).font(.riffvelioBold).lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.trailing, home ? 40 : 0)
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).handCursor()
        .background(Color.riffvelioOverlay.opacity(hovered ? 0.21 : 0.105))
        .clipShape(RoundedRectangle(cornerRadius: RiffvelioLayout.artworkRadius))
        .overlay(alignment: .trailing) {
            if home && hovered && page != .settings && page != .history {
                CollectionPlayback(page: page, shortcut: true).padding(.trailing, 8)
            }
        }
        .riffvelioHover { pointerInside = $0 }
        .animation(scrolling?.active == true ? nil : .easeOut(duration: 0.16), value: hovered)
        .preference(key: ShortcutTintKey.self, value: home && hovered ? tint : nil)
        .task(id: key) {
            artworkTint = nil
            guard let url = store.artURL(key) else { return }
            let color = await Task.detached(priority: .utility) { shortcutTint(url) }.value
            if !Task.isCancelled { artworkTint = color }
        }
    }
}
