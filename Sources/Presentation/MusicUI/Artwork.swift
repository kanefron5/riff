import AppState
import ImageIO
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

// NSCache supports concurrent access. Keep the shared cache behind one owner.
private final class ImageCacheStorage: @unchecked Sendable {
    let cache: NSCache<NSString, NSImage> = {
        let result = NSCache<NSString, NSImage>()
        result.totalCostLimit = 92 * 1024 * 1024
        return result
    }()
}

private enum ImageCache {
    private static let storage = ImageCacheStorage()

    static func load(_ url: URL, pixels: Int) -> NSImage? {
        let key = (url.path + "@\(pixels)") as NSString
        if let hit = storage.cache.object(forKey: key) { return hit }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let result = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        storage.cache.setObject(result, forKey: key, cost: image.bytesPerRow * image.height)
        return result
    }
}

// Use the same cached thumbnail as the shortcut. Give saturated pixels more
// weight so a white border or a dark background does not wash out the tint.
package func shortcutTint(_ url: URL) -> Color? {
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

package struct Art: View {
    package init(key: String?, size: CGFloat, artist: Bool = false, radius: CGFloat = RiffvelioLayout.artworkRadius) {
        self.key = key
        self.size = size
        self.artist = artist
        self.radius = radius
    }

    @Environment(Store.self) var store
    var key: String?
    var size: CGFloat
    var artist = false
    var radius: CGFloat = RiffvelioLayout.artworkRadius
    @State private var loaded: NSImage?
    package var body: some View {
        Group {
            if let loaded { Image(nsImage: loaded).resizable().scaledToFill() }
            else {
                ZStack {
                    Color.riffvelioSurface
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

package struct Cover: View {
    package init(page: Page, size: CGFloat, square: Bool = false) {
        self.page = page
        self.square = square
        self.size = size
    }

    @Environment(Store.self) var store
    var page: Page
    var size: CGFloat
    var square = false
    package var body: some View {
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
                let keys = store.catalog.artworkKeys(for: page)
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
                    size: size, artist: page.isArtist && !square, radius: square ? 0 : RiffvelioLayout.artworkRadius)
            }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: square ? 0 : (page.isArtist ? size/2 : RiffvelioLayout.artworkRadius)))
    }

    func gradient(_ first: Int, _ last: Int, _ symbol: String) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: first), Color(hex: last)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: symbol).font(.system(size: size * 0.30, weight: .bold)).foregroundStyle(.white)
        }
    }
}

// Artwork used in track lists shows the playback action while the row is hovered.
package struct TrackArtwork: View {
    let key: String?
    let size: CGFloat
    let hovered: Bool
    let running: Bool

    package init(key: String?, size: CGFloat, hovered: Bool, running: Bool) {
        self.key = key
        self.size = size
        self.hovered = hovered
        self.running = running
    }

    package var body: some View {
        Art(key: key, size: size)
            .overlay {
                if hovered {
                    RoundedRectangle(cornerRadius: RiffvelioLayout.artworkRadius)
                        .fill(.black.opacity(0.35))
                    Image(systemName: running ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
    }
}
