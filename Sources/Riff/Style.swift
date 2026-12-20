import SwiftUI
import ImageIO

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255, opacity: 1)
    }
    static let greenRI = Color(hex: 0x1ed760)
    static let paneRI = Color(hex: 0x121212)
    static let raised = Color(hex: 0x1f1f1f)
    static let muted = Color(hex: 0xb3b3b3)
}

extension View {
    func pane() -> some View {
        self.background(Color.paneRI).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    func icon(_ size: CGFloat = 16, weight: Font.Weight = .medium) -> some View {
        self.font(.system(size: size, weight: weight)).frame(width: size+4, height: size+4)
    }
}

private struct HandCursor: ViewModifier {
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        content.pointerStyle(enabled ? .link : nil)
    }
}

extension View {
    func handCursor() -> some View { modifier(HandCursor()) }
}

struct RiffButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PlainButtonStyle().makeBody(configuration: configuration).handCursor()
    }
}

struct CollectionHover: ViewModifier {
    @Environment(Store.self) private var store
    let page: Page
    let inset: CGFloat
    var cardSize: CGFloat? = nil
    @State private var hovered = false

    func body(content: Content) -> some View {
        let selected = cardSize == nil && store.page == page
        content
            .buttonStyle(.plain).handCursor()
            .background(selected ? Color(hex: hovered ? 0x333333 : 0x292929) : hovered ? Color.raised : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .topLeading) {
                if hovered {
                    ZStack {
                        if let cardSize {
                            RoundedRectangle(cornerRadius: page.isArtist ? cardSize / 2 : 4)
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
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.13), value: hovered)
    }

}

struct CollectionPlayback: View {
    @Environment(Store.self) private var store
    let page: Page
    var cardSize: CGFloat? = nil
    var shortcut = false

    @ViewBuilder var body: some View {
        let catalog = store.catalog
        let tracks = page == .replays
            ? HistoryStats(store.listens).topIDs.compactMap { catalog.byID[$0] }
            : catalog.items(page)
        if !tracks.isEmpty {
            let queue = store.player.queue
            let current = store.currentID != nil && queue.count == tracks.count &&
                (store.player.shuffled
                    ? queue.map(\.id).sorted() == tracks.map(\.id).sorted()
                    : queue.elementsEqual(tracks) { $0.id == $1.id })
            let playing = current && store.isPlaying
            let action = {
                if current { store.player.toggle() }
                else { store.player.play(tracks, at: store.player.shuffled ? tracks.indices.randomElement() ?? 0 : 0) }
            }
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
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: page.isArtist ? 24 : 4))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).handCursor()
                .accessibilityLabel(playing ? "Пауза" : "Слушать")
            }
        }
    }
}

struct HoverButton: ButtonStyle {
    var base: Color = .clear
    var radius: CGFloat = 6
    var light: Double = 0.075
    func makeBody(configuration: Configuration) -> some View {
        HoverSurface(content: configuration.label, pressed: configuration.isPressed, base: base, radius: radius, light: light)
    }
    struct HoverSurface<Content: View>: View {
        let content: Content
        let pressed: Bool
        let base: Color
        let radius: CGFloat
        let light: Double
        @State var hovered = false
        var body: some View {
            content.contentShape(Rectangle()).background(hovered ? Color.white.opacity(light) : Color.clear)
                .background(base).clipShape(RoundedRectangle(cornerRadius: radius))
                .handCursor().opacity(pressed ? 0.75 : 1).onHover { hovered = $0 }
        }
    }
}

struct Glyph: View {
    let symbol: String
    let label: String
    var size: CGFloat = 16
    var side: CGFloat = 32
    var active = false
    var background: Color = .clear
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    init(_ symbol: String, _ label: String, size: CGFloat = 16, side: CGFloat = 32,
         active: Bool = false, background: Color = .clear, action: @escaping () -> Void) {
        self.symbol = symbol; self.label = label; self.size = size; self.side = side
        self.active = active; self.background = background; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).icon(size)
                .foregroundStyle(active ? Color.greenRI : hovered ? .white : .muted)
                .frame(width: side, height: side)
                .background(background, in: Circle()).contentShape(Rectangle())
        }
        .buttonStyle(.plain).handCursor()
        .onHover { hovered = $0 }
        .scaleEffect(hovered && enabled ? 1.055 : 1)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel(label).help(label)
    }
}

struct PlayButton: View {
    var playing = false
    var side: CGFloat = 56
    var light = false
    var action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: side * 0.36, weight: .bold)).offset(x: playing ? 0 : side * 0.026)
                .foregroundStyle(.black).frame(width: side, height: side)
                .background(light ? Color.white : .greenRI, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).handCursor()
        .onHover { hovered = $0 }
        .scaleEffect(hovered ? 1.055 : 1)
        .accessibilityLabel(playing ? "Пауза" : "Слушать").help(playing ? "Пауза" : "Слушать")
    }
}

struct Chip: View {
    let title: String
    var active = false
    var action: () -> Void
    @State private var hovered = false
    var body: some View {
        Button(action: action) {
            Text(title).lineLimit(1).font(.system(size: 14))
                .foregroundStyle(active ? .black : .white)
                .padding(.horizontal, 12).frame(height: 32)
                .background(active ? Color.white : .white.opacity(hovered ? 0.2 : 0.1), in: Capsule())
                .contentShape(Capsule())
        }.buttonStyle(.plain).handCursor().onHover { hovered = $0 }.fixedSize()
    }
}

struct GreenButton: View {
    let title: String
    var icon: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.system(size: 14, weight: .bold)).lineLimit(1)
            .foregroundStyle(.black).padding(.horizontal, 19).frame(height: 40)
        }.buttonStyle(HoverButton(base: .greenRI, radius: 24, light: 0.18))
    }
}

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

private enum ImageCache {
    static let cache: NSCache<NSString,NSImage> = {
        let result = NSCache<NSString,NSImage>()
        result.totalCostLimit = 92 * 1024 * 1024
        return result
    }()

    static func load(_ url: URL, pixels: Int) -> NSImage? {
        let key = (url.path + "@\(pixels)") as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let result = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        cache.setObject(result, forKey: key, cost: image.bytesPerRow * image.height)
        return result
    }
}

// Use the same cached thumbnail as the shortcut. Give saturated pixels more
// weight so a white border or a dark background does not wash out the tint.
func shortcutTint(_ url: URL) -> Color? {
    guard let image = ImageCache.load(url, pixels: 144)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
          let ctx = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 64,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
    var sum = SIMD3<Double>.zero
    for i in stride(from: 0, to: 1024, by: 4) {
        let rgb = SIMD3(Double(bytes[i]), Double(bytes[i+1]), Double(bytes[i+2])) / 255
        let chroma = rgb.max() - rgb.min()
        sum += rgb * (0.025 + chroma * chroma)
    }
    guard sum.max() > 0 else { return nil }
    let tint = sum / sum.max() * 0.32 + 0.055
    return Color(red: tint.x, green: tint.y, blue: tint.z)
}

struct Art: View {
    @Environment(Store.self) var store
    var key: String?
    var size: CGFloat
    var artist = false
    var radius: CGFloat = 4
    @State private var loaded: NSImage?
    var body: some View {
        Group {
            if let loaded { Image(nsImage: loaded).resizable().scaledToFill() }
            else {
                ZStack {
                    Color(hex: 0x242424)
                    Image(systemName: artist ? "person.wave.2" : "music.note")
                        .font(.system(size: size * 0.32, weight: .light)).foregroundStyle(Color.muted)
                }
            }
        }
        .frame(width: size, height: size).clipped()
        .clipShape(RoundedRectangle(cornerRadius: artist ? size / 2 : radius))
        .task(id: key) {
            loaded = nil
            guard let url = store.artURL(key) else { return }
            let pixels = size <= 64 ? 144 : size <= 200 ? 424 : 800
            let image = await Task.detached(priority: .userInitiated) { ImageCache.load(url, pixels: pixels) }.value
            if !Task.isCancelled { loaded = image }
        }
    }
}

struct Cover: View {
    @Environment(Store.self) var store
    var page: Page
    var size: CGFloat
    var square = false
    var body: some View {
        Group {
            switch page {
            case .favorites: ZStack {
                    LinearGradient(colors: [Color(hex: 0x4000ef), Color(hex: 0x857be7), Color(hex: 0xc3efd9)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "heart.fill").font(.system(size: size * 0.30, weight: .bold)).foregroundStyle(.white)
                }
            case .tracks: gradient(0x096252, 0x52cdb1, "music.note.list")
            case .history: gradient(0x733314, 0xdb9049, "clock.arrow.circlepath")
            case .replays: gradient(0xbd2066, 0xff9644, "repeat")
            case .settings: gradient(0x283a54, 0x6799d1, "gearshape.fill")
            case .playlist:
                let keys = playlistArt()
                if keys.count == 4 {
                    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                        ForEach(0..<2, id: \.self) { i in
                            GridRow { ForEach(0..<2, id: \.self) { j in
                                Art(key: keys[i*2+j], size: size/2, radius: 0)
                            } }
                        }
                    }
                } else { Art(key: keys.first, size: size) }
            default:
                Art(key: store.catalog.items(page).first(where: { $0.artwork != nil })?.artwork,
                    size: size, artist: page.isArtist && !square, radius: square ? 0 : 4)
            }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: square ? 0 : (page.isArtist ? size/2 : 4)))
    }

    func playlistArt() -> [String] {
        var images = [String]()
        for t in store.catalog.items(page) {
            if let k = t.artwork, !images.contains(k) { images.append(k) }
            if images.count == 4 { break }
        }
        return images
    }

    func gradient(_ first: Int, _ last: Int, _ symbol: String) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: first), Color(hex: last)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: symbol).font(.system(size: size * 0.30, weight: .bold)).foregroundStyle(.white)
        }
    }
}

struct TrackActions: View {
    @Environment(Store.self) var store
    let track: Track
    var playlist: Playlist? = nil
    var body: some View {
        Button(store.liked(track) ? "Удалить из любимых" : "В любимые треки") { store.favorite(track) }
        if store.recommendations {
            Button("Радио по треку") { store.radio(track) }.disabled(store.offline(track))
        }
        Menu("Добавить в плейлист") {
            Button("Новый плейлист…") { store.dialog = .newPlaylist([track.id]) }
            Divider()
            ForEach(store.catalog.playlists) { list in
                Button { store.change(track, in: list) } label: {
                    if list.trackIDs.contains(track.id) { Label(list.name, systemImage: "checkmark") }
                    else { Text(list.name) }
                }
            }
        }
        if let playlist {
            Button("Убрать из плейлиста") { store.change(track, in: playlist) }
            Button("Переместить вверх") { store.change(track, in: playlist, move: -1) }
                .disabled(playlist.trackIDs.first == track.id)
            Button("Переместить вниз") { store.change(track, in: playlist, move: 1) }
                .disabled(playlist.trackIDs.last == track.id)
        }
        Button("Играть следующей") {
            store.player.enqueue(track, next: true)
            store.message("Добавлено в очередь")
        }
        Button("Добавить в конец очереди") {
            store.player.enqueue(track)
            store.message("Добавлено в конец очереди")
        }
        Divider()
        ForEach(track.artists, id: \.self) { name in
            Button("К исполнителю · " + name) { store.go(.artist(name)) }
        }
        Button("К альбому · " + track.album) { store.go(.album(track.albumKey)) }
        Divider()
        Button("Показать в Finder") {
            if let url = store.file(track) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }.disabled(store.offline(track))
    }
}
