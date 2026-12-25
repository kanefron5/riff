import RiffvelioLocalization
import AppState
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

package struct ArtistLink: View {
    package init(name: String, color: Color = .muted, hoverColor: Color = .riffvelioText) {
        self.name = name
        self.color = color
        self.hoverColor = hoverColor
    }

    @Environment(Store.self) var store
    var name: String
    var color: Color = .muted
    var hoverColor: Color = .riffvelioText
    @State private var hovered = false
    package var body: some View {
        Button { store.go(.artist(name)) } label: {
            Text(MetadataPlaceholder.display(name)).underline(hovered).lineLimit(1).foregroundStyle(hovered ? hoverColor : color)
        }.buttonStyle(.plain).handCursor().riffvelioHover { hovered = $0 }.help(name)
    }
}

package struct ArtistLine: View {
    package init(track: Track, color: Color = .muted) {
        self.track = track
        self.color = color
    }

    let track: Track
    var color: Color = .muted
    package var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(track.artists.enumerated()), id: \.offset) { i, name in
                if i > 0 { Text(", ").foregroundStyle(color) }
                ArtistLink(name: name, color: color)
            }
        }.lineLimit(1)
    }
}

package struct FavoriteButton: View {
    package init(track: Track, size: CGFloat = 16) {
        self.track = track
        self.size = size
    }

    @Environment(Store.self) private var store
    let track: Track
    var size: CGFloat = 16
    package var body: some View {
        let liked = store.liked(track)
        Glyph(liked ? "checkmark.circle.fill" : "plus.circle", liked ? L("remove.from.favorites") : L("add.to.favorites"),
              size: size, side: size+12, active: liked) { store.favorite(track) }
    }
}
