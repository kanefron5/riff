import AppState
import RiffDomain
import RiffUI
import SwiftUI

package struct CollectionHover: ViewModifier {
    package init(page: Page, inset: CGFloat, cardSize: CGFloat? = nil) {
        self.page = page
        self.inset = inset
        self.cardSize = cardSize
    }

    @Environment(Store.self) private var store
    let page: Page
    let inset: CGFloat
    var cardSize: CGFloat? = nil
    @Environment(HomeScroll.self) private var scrolling: HomeScroll?
    @State private var pointerInside = false
    private var hovered: Bool { pointerInside && scrolling?.active != true }

    package func body(content: Content) -> some View {
        let selected = cardSize == nil && store.page == page
        content
            .buttonStyle(.plain).handCursor()
            .background(selected ? (hovered ? Color.riffHoveredSelection : .riffSelection) : hovered ? Color.raised : .clear,
                        in: RoundedRectangle(cornerRadius: RiffLayout.rowRadius))
            .overlay(alignment: .topLeading) {
                if hovered {
                    ZStack {
                        if let cardSize {
                            RoundedRectangle(cornerRadius: page.isArtist ? cardSize / 2 : RiffLayout.artworkRadius)
                                .fill(.black.opacity(0.24))
                                .frame(width: cardSize, height: cardSize)
                                .allowsHitTesting(false)
                        }
                        CollectionPlayback(page: page, cardSize: cardSize)
                    }
                    .padding(inset)
                }
            }
            .contentShape(Rectangle())
            .onHover { pointerInside = $0 }
            .animation(scrolling?.active == true ? nil : .easeOut(duration: 0.13), value: hovered)
    }
}

package struct CollectionPlayback: View {
    package init(page: Page, cardSize: CGFloat? = nil, shortcut: Bool = false) {
        self.page = page
        self.shortcut = shortcut
        self.cardSize = cardSize
    }

    @Environment(Store.self) private var store
    let page: Page
    var cardSize: CGFloat? = nil
    var shortcut = false

    @ViewBuilder package var body: some View {
        let tracks = store.catalog.playbackItems(page, stats: HistoryStats(store.listens))
        if !tracks.isEmpty {
            let current = store.currentID != nil && store.player.queueMatches(tracks)
            let playing = current && store.isPlaying
            let action = { store.player.playOrToggle(tracks, current: current) }
            if shortcut {
                PlayButton(playing: playing, side: 32, action: action)
                    .shadow(color: .black.opacity(0.42), radius: 5, y: 3)
            } else if let cardSize {
                PlayButton(playing: playing, side: min(48, cardSize * 0.4), action: action)
                    .shadow(color: .black.opacity(0.35), radius: 5, y: 3)
                    .padding(8)
                    .frame(width: cardSize, height: cardSize, alignment: .bottomTrailing)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            } else {
                Button(action: action) {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: page.isArtist ? 24 : RiffLayout.artworkRadius))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).handCursor()
                .accessibilityLabel(playing ? "Пауза" : "Слушать")
            }
        }
    }
}
