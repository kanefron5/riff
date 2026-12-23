import Foundation
import ImageIO
import SwiftUI

private struct ArtworkBitmap: @unchecked Sendable {
    let image: CGImage
}

private actor RemoteArtworkLoader {
    static let shared = RemoteArtworkLoader()

    private final class Box: NSObject {
        let bitmap: ArtworkBitmap
        init(_ bitmap: ArtworkBitmap) { self.bitmap = bitmap }
    }

    private let cache: NSCache<NSURL, Box> = {
        let cache = NSCache<NSURL, Box>()
        cache.totalCostLimit = 64 * 1024 * 1024
        cache.countLimit = 400
        return cache
    }()
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()
    private var inFlight: [URL: Task<ArtworkBitmap?, Never>] = [:]
    private var missing = Set<URL>()

    func load(_ url: URL) async -> ArtworkBitmap? {
        if let box = cache.object(forKey: url as NSURL) { return box.bitmap }
        if missing.contains(url) { return nil }
        if let task = inFlight[url] { return await task.value }
        let session = session
        let task = Task.detached(priority: .utility) { () -> (ArtworkBitmap?, Bool) in
            do {
                if url.isFileURL {
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return (nil, false) }
                    return (ArtworkBitmap(image: image), false)
                }
                let (data, response) = try await session.data(from: url)
                let status = (response as? HTTPURLResponse)?.statusCode
                if status == 404 { return (nil, true) }
                guard status == 200,
                      let source = CGImageSourceCreateWithData(data as CFData, nil) else { return (nil, false) }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 500,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                    return (nil, false)
                }
                return (ArtworkBitmap(image: image), false)
            } catch {
                return (nil, false)
            }
        }
        let result = Task { await task.value.0 }
        inFlight[url] = result
        let (bitmap, notFound) = await task.value
        inFlight[url] = nil
        if let bitmap {
            cache.setObject(Box(bitmap), forKey: url as NSURL, cost: bitmap.image.bytesPerRow * bitmap.image.height)
        } else if notFound {
            missing.insert(url)
        }
        return bitmap
    }
}

public struct RemoteArtwork: View {
    private let url: URL?
    private let size: CGFloat
    @State private var bitmap: ArtworkBitmap?

    public init(url: URL?, size: CGFloat) {
        self.url = url
        self.size = size
    }

    public var body: some View {
        Group {
            if let bitmap {
                Image(decorative: bitmap.image, scale: 1).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.riffSurface
                    Image(systemName: "opticaldisc")
                        .font(.system(size: size * 0.32, weight: .light))
                        .foregroundStyle(Color.muted)
                }
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: RiffLayout.artworkRadius))
        .task(id: url) {
            bitmap = nil
            guard let url else { return }
            let image = await RemoteArtworkLoader.shared.load(url)
            if !Task.isCancelled { bitmap = image }
        }
    }
}
