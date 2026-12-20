import RiffUI
import SwiftUI

struct ArtistLink: View {
    @Environment(Store.self) var store
    var name: String
    var color: Color = .muted
    @State private var hovered = false
    var body: some View {
        Button { store.go(.artist(name)) } label: {
            Text(name).underline(hovered).lineLimit(1).foregroundStyle(hovered ? .white : color)
        }.buttonStyle(.plain).handCursor().onHover { hovered = $0 }.help(name)
    }
}

struct ArtistLine: View {
    let track: Track
    var color: Color = .muted
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(track.artists.enumerated()), id: \.offset) { i, name in
                if i > 0 { Text(", ").foregroundStyle(color) }
                ArtistLink(name: name, color: color)
            }
        }.lineLimit(1)
    }
}

struct FavoriteButton: View {
    @Environment(Store.self) private var store
    let track: Track
    var size: CGFloat = 16
    var body: some View {
        let liked = store.liked(track)
        Glyph(liked ? "checkmark.circle.fill" : "plus.circle", liked ? "Удалить из любимых" : "В любимые треки",
              size: size, side: size+12, active: liked) { store.favorite(track) }
    }
}
