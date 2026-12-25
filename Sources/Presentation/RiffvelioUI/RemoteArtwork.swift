import RiffvelioDiagnostics
import CryptoKit
import Foundation
import ImageIO
import RiffvelioDomain
import SwiftUI

private struct ArtworkBitmap: @unchecked Sendable {
    let image: CGImage

    static func decode(_ data: Data) -> Self? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 500,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { Self(image: $0) }
    }
}

private actor RemoteArtworkLoader {
    static let shared = RemoteArtworkLoader()

    private final class Box: NSObject {
        let bitmap: ArtworkBitmap
        init(_ bitmap: ArtworkBitmap) { self.bitmap = bitmap }
    }

    private struct Key: Hashable {
        let url: URL
        let directory: URL

        var memoryKey: NSString { (directory.absoluteString + "|" + url.absoluteString) as NSString }
        var file: URL {
            let hash = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
            return StorageUsage.releaseArtworkDirectory(in: directory).appendingPathComponent(hash)
        }
    }

    private struct Result: Sendable {
        var bitmap: ArtworkBitmap?
        var data: Data?
        var missing = false
    }

    private let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.totalCostLimit = 64 * 1024 * 1024
        cache.countLimit = 400
        return cache
    }()
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()
    private var inFlight: [Key: Task<Result, Never>] = [:]
    private var missing = Set<Key>()
    private var generation = 0

    func load(_ url: URL, directory: URL) async -> ArtworkBitmap? {
        let key = Key(url: url, directory: directory)
        if let box = cache.object(forKey: key.memoryKey) { return box.bitmap }
        if missing.contains(key) { return nil }
        if let task = inFlight[key] { return await task.value.bitmap }
        let session = session
        let currentGeneration = generation
        let trace = Diagnostics.shared.begin(.artwork)
        let task = Task.detached(priority: .utility) { () -> Result in
            if url.isFileURL {
                let bitmap = (try? Data(contentsOf: url)).flatMap(ArtworkBitmap.decode)
                return Result(bitmap: bitmap)
            }
            if let data = try? Data(contentsOf: key.file) {
                if let bitmap = ArtworkBitmap.decode(data) {
                    trace.note(.cacheRead, outcome: .hit)
                    return Result(bitmap: bitmap)
                }
                trace.failed(.cacheRead, failure: .corrupted)
                trace.note(.cacheRead, outcome: .fallback)
            }
            do {
                let (data, response) = try await Diagnostics.shared.request(URLRequest(url: url), session: session, service: .artwork, trace: trace)
                let status = (response as? HTTPURLResponse)?.statusCode
                if status == 404 { return Result(missing: true) }
                guard status == 200 else {
                    trace.failed(.response, failure: status == nil ? .invalidResponse : .http, metrics: [.code: status ?? 0])
                    return Result()
                }
                guard let bitmap = ArtworkBitmap.decode(data) else {
                    trace.failed(.decode, failure: .decoding)
                    return Result()
                }
                return Result(bitmap: bitmap, data: data)
            } catch {
                return Result()
            }
        }
        inFlight[key] = task
        let result = await task.value
        guard generation == currentGeneration else { return nil }
        inFlight[key] = nil
        if let bitmap = result.bitmap {
            cache.setObject(Box(bitmap), forKey: key.memoryKey, cost: bitmap.image.bytesPerRow * bitmap.image.height)
            if let data = result.data {
                let folder = StorageUsage.releaseArtworkDirectory(in: directory)
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try data.write(to: key.file, options: .atomic)
                } catch {
                    // The image can still be displayed if storage is unavailable.
                    trace.failed(.cacheWrite, error: error)
                }
            }
        } else if result.missing {
            missing.insert(key)
        }
        return result.bitmap
    }

    func clear(in directory: URL) throws {
        generation += 1
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
        missing.removeAll()
        cache.removeAllObjects()
        let folder = StorageUsage.releaseArtworkDirectory(in: directory)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }
}

public struct RemoteArtwork: View {
    private let url: URL?
    private let size: CGFloat
    private let directory: URL
    @State private var bitmap: ArtworkBitmap?

    public init(url: URL?, size: CGFloat, directory: URL) {
        self.url = url
        self.size = size
        self.directory = directory
    }

    public static func clearCache(in directory: URL) async throws {
        try await RemoteArtworkLoader.shared.clear(in: directory)
    }

    public var body: some View {
        Group {
            if let bitmap {
                Image(decorative: bitmap.image, scale: 1).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.riffvelioSurface
                    Image(systemName: "opticaldisc")
                        .font(.system(size: size * 0.32, weight: .light))
                        .foregroundStyle(Color.muted)
                }
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: RiffvelioLayout.artworkRadius))
        .task(id: url) {
            bitmap = nil
            guard let url else { return }
            let image = await RemoteArtworkLoader.shared.load(url, directory: directory)
            if !Task.isCancelled { bitmap = image }
        }
    }
}
