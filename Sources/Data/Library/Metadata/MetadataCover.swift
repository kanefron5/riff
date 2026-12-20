import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension Metadata {
    private static let imageTypes = ["jpg", "jpeg", "png", "webp", "heic", "heif", "tiff", "bmp"]
    static let imageExtensions = Set(imageTypes)
    private static let maxImageSize = 32 * 1024 * 1024

    static func sidecar(for url: URL, images: [String: URL]) -> URL? {
        guard !images.isEmpty else { return nil }
        let base = url.deletingPathExtension().lastPathComponent.lowercased()
        for name in [base, "cover", "folder", "front", "album", "albumart", "artwork"] {
            for suffix in imageTypes {
                if let file = images[name + "." + suffix] { return file }
            }
        }
        return nil
    }

    static func cacheSidecar(_ url: URL, in directory: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink == false, let size = values.fileSize,
              size > 0, size <= maxImageSize, let data = try? Data(contentsOf: url) else { return nil }
        return cacheArtwork(data, in: directory)
    }

    /// Cache locally by content, not by USB mount path or filename. The same cover embedded in
    /// every song of an album needs only one thumbnail and one JPEG encoding operation.
    static func cacheArtwork(_ data: Data, in directory: URL) -> String? {
        guard !data.isEmpty, data.count <= maxImageSize else { return nil }
        let filename = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() + ".jpg"
        let target = directory.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: target.path) { return filename }
        return autoreleasepool {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 800
            ]
            let jpeg = NSMutableData()
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  let dest = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { return nil }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try (jpeg as Data).write(to: target, options: .atomic)
                return filename
            } catch {
                return nil
            }
        }
    }

    /// AVFoundation exposes Vorbis comments but may omit separate FLAC PICTURE blocks.
    /// Walk just the metadata headers and prefer the front cover (picture type 3).
    static func flacPicture(_ url: URL) throws -> Data? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard try handle.read(upToCount: 4) == Data("fLaC".utf8) else { return nil }
        var alternative: Data?
        for _ in 0..<512 {
            guard let header = try handle.read(upToCount: 4), header.count == 4 else { break }
            let length = header.dropFirst().reduce(0) { ($0 << 8) | Int($1) }
            if header[0] & 0x7f == 6 {
                guard length >= 32, let block = try handle.read(upToCount: length), block.count == length else { break }
                var offset = 0
                func word() throws -> Int {
                    guard offset + 4 <= length else { throw Failure.unreadable }
                    defer { offset += 4 }
                    return block[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) }
                }
                let type = try word()
                let mime = try word()
                offset += mime
                let description = try word()
                offset += description + 16 // width, height, bit depth, palette size
                let size = try word()
                if size > 0, offset + size <= length, type == 3 || alternative == nil {
                    let picture = block.subdata(in: offset..<(offset + size))
                    if type == 3 { return picture }
                    alternative = picture
                }
            } else {
                try handle.seek(toOffset: handle.offset() + UInt64(length))
            }
            if header[0] & 0x80 != 0 { break }
        }
        return alternative
    }
}
