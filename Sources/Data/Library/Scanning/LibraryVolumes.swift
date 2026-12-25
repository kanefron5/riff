import RiffvelioLocalization
import Foundation
import RiffvelioDomain

/// A path is only a hint. In particular, /Volumes/Music can belong to a different
/// disk after eject. Never walk or expose a path until the volume identity matches.
enum LibraryVolumes {
    private static let bookmarkPrefix = "bookmark:"
    private static let keys: Set<URLResourceKey> = [.volumeUUIDStringKey, .volumeURLKey, .isDirectoryKey]

    static func source(at url: URL, automatic: Bool) throws -> Source {
        guard url.isFileURL else { throw LibraryError(L("choose.a.local.folder")) }
        let folder = url.standardizedFileURL.resolvingSymlinksInPath()
        let info = try folder.resourceValues(forKeys: keys)
        guard info.isDirectory == true, let root = info.volume,
              let relative = relativePath(of: folder, to: root), FileManager.default.isReadableFile(atPath: folder.path)
        else { throw LibraryError(L("folder.cannot.be.read")) }
        let identity: String
        if let uuid = info.volumeUUIDString, !uuid.isEmpty {
            identity = uuid
        } else {
            // Some filesystems expose no UUID. Require a resolvable local bookmark
            // rather than falling back to trusting a reusable mount point.
            let bookmark = try folder.bookmarkData(options: [.minimalBookmark])
            identity = bookmarkPrefix + bookmark.base64EncodedString()
        }
        let name = FileManager.default.displayName(atPath: folder.path)
        return Source(id: UUID().uuidString, name: name, path: folder.path, volumeID: identity,
                      relativePath: relative, automatic: automatic, lastScan: nil, online: true)
    }

    private static func relativePath(of url: URL, to root: URL) -> String? {
        let path = url.pathComponents
        let base = root.pathComponents
        guard path.starts(with: base) else { return nil }
        return path.dropFirst(base.count).joined(separator: "/")
    }

    static func resolve(_ source: Source, mountedRoots: [URL]? = nil) -> URL? {
        if source.volumeID.hasPrefix(bookmarkPrefix) {
            var stale = false
            guard let bookmark = Data(base64Encoded: String(source.volumeID.dropFirst(bookmarkPrefix.count))),
                  let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                     relativeTo: nil, bookmarkDataIsStale: &stale),
                  (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
                  FileManager.default.isReadableFile(atPath: url.path) else { return nil }
            return url
        }

        func matches(_ url: URL) -> Bool {
            let folder = url.resolvingSymlinksInPath()
            guard let info = try? folder.resourceValues(forKeys: keys), info.volumeUUIDString == source.volumeID,
                  info.isDirectory == true, let root = info.volume,
                  relativePath(of: folder, to: root) == source.relativePath else { return false }
            return FileManager.default.isReadableFile(atPath: folder.path)
        }

        let hint = URL(fileURLWithPath: source.path, isDirectory: true)
        if matches(hint) { return hint }
        let roots = mountedRoots ?? FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeUUIDStringKey], options: [.skipHiddenVolumes]) ?? []
        for root in roots {
            guard (try? root.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString == source.volumeID
            else { continue }
            // appendingPathComponent("", isDirectory: true) yields a doubled
            // trailing slash for a mounted volume selected as the source.
            let candidate = source.relativePath.isEmpty
                ? root
                : root.appendingPathComponent(source.relativePath, isDirectory: true)
            if matches(candidate) { return candidate }
        }
        return nil
    }
}
