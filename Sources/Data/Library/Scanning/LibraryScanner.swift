import RiffvelioLocalization
import RiffvelioDiagnostics
import Darwin
import Foundation
import RiffvelioDomain

/// Enumeration, file identity checks and tag reads run off the database actor. Only
/// a complete directory traversal is eligible to change membership of a source.
enum LibraryScanner {
    typealias Reader = @Sendable (URL, URL, URL?) async throws -> AudioTags

    struct Previous: Sendable {
        let id: String
        let path: String
        let identity: String
        let signature: String
        let artwork: String?
        let visible: Bool
    }

    struct Item: Sendable {
        let url: URL
        let path: String
        let identity: String
        let signature: String
        let sidecar: URL?
    }

    struct Change: Sendable {
        let id: String
        let item: Item
        let tags: AudioTags
    }

    private enum ReadResult: Sendable {
        case success(Change), failed(DiagnosticFailure), ignored
    }

    struct Batch: Sendable {
        let root: URL
        let stamp: Stamp
        var changes: [Change] = []
        var artworkOnly = Set<String>()
        var restored: [String] = []
        var missing: [String] = []
        var errors = 0

        func validate(_ source: Source) throws {
            try Task.checkCancellation()
            guard LibraryVolumes.resolve(source)?.path == root.path, try Stamp(root) == stamp else {
                throw interrupted
            }
        }
    }

    /// The device number is only compared within a single scan. It can change on remount.
    struct Stamp: Equatable, Sendable {
        let device: dev_t
        let identity: String
        let signature: String
        let kind: mode_t

        init(_ url: URL) throws {
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw interrupted }
            device = info.st_dev
            kind = info.st_mode & S_IFMT
            identity = "\(info.st_ino)-\(info.st_birthtimespec.tv_sec)-\(info.st_birthtimespec.tv_nsec)"
            signature = "\(info.st_size)-\(info.st_mtimespec.tv_sec)-\(info.st_mtimespec.tv_nsec)"
        }
    }

    static let interrupted = LibraryError(L("folder.changed.or.drive.disconnected"), failure: .unavailable)

    private struct Directory {
        let url: URL
        let stamp: Stamp
        let prefix: String
    }

    private static func enumerate(_ root: URL, stamp: Stamp) throws -> ([Item], [Directory]) {
        let manager = FileManager.default
        var items: [Item] = []
        var folders = [Directory(url: root, stamp: stamp, prefix: "")]
        var cursor = 0
        while cursor < folders.count {
            try Task.checkCancellation()
            let folder = folders[cursor]
            cursor += 1
            let files = try manager.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: [.isPackageKey],
                                                        options: [.skipsHiddenFiles])
            var images: [String: URL] = [:]
            var audio: [(URL, Stamp)] = []
            for file in files {
                try Task.checkCancellation()
                let entry = try Stamp(file)
                guard entry.device == stamp.device else { continue }
                switch entry.kind {
                case S_IFDIR:
                    if try file.resourceValues(forKeys: [.isPackageKey]).isPackage != true {
                        folders.append(Directory(url: file, stamp: entry, prefix: folder.prefix + file.lastPathComponent + "/"))
                    }
                case S_IFREG:
                    let ext = file.pathExtension.lowercased()
                    if Metadata.extensions.contains(ext) {
                        audio.append((file, entry))
                    } else if Metadata.imageExtensions.contains(ext) {
                        images[file.lastPathComponent.lowercased()] = file
                    }
                default: continue // In particular, never follow symlinks out of a source.
                }
            }
            for (file, entry) in audio {
                let relative = folder.prefix + file.lastPathComponent
                var signature = entry.signature
                let sidecar = Metadata.sidecar(for: file, images: images)
                if let sidecar {
                    let picture = try Stamp(sidecar)
                    signature += "|\(picture.identity)|\(picture.signature)|\(sidecar.lastPathComponent)"
                }
                items.append(Item(url: file, path: relative, identity: entry.identity,
                                  signature: signature, sidecar: sidecar))
            }
        }
        return (items, folders)
    }

    static func run(source: Source, previous: [Previous], cache: URL, reader: @escaping Reader,
                    trace suppliedTrace: DiagnosticTrace? = nil,
                    progress: @escaping @Sendable (Int) -> Void) async throws -> Batch {
        let trace = suppliedTrace ?? Diagnostics.shared.begin(.scan)
        guard let root = LibraryVolumes.resolve(source) else { throw interrupted }
        let stamp = try Stamp(root)
        guard stamp.kind == S_IFDIR else { throw interrupted }
        let (items, folders) = try enumerate(root, stamp: stamp)
        var batch = Batch(root: root, stamp: stamp)
        let paths = Set(items.map(\.path))
        let byPath = Dictionary(previous.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        // A unique inode + birth time keeps likes and play counts when a track is moved.
        var disappeared = Dictionary(grouping: previous.filter { !paths.contains($0.path) }, by: \.identity)
        var pending: [(Item, String)] = []
        var reused = Set<String>()
        for item in items {
            try Task.checkCancellation()
            let old = byPath[item.path]
            if let old, old.identity == item.identity, old.signature == item.signature,
               old.artwork.map({ FileManager.default.fileExists(atPath: cache.appendingPathComponent($0).path) }) ?? true {
                if !old.visible { batch.restored.append(old.id) }
                continue
            }
            var id = old?.id
            if id == nil, let matches = disappeared.removeValue(forKey: item.identity),
               matches.count == 1, let match = matches.first {
                id = match.id
                reused.insert(match.id)
            }
            pending.append((item, id ?? UUID().uuidString))
        }
        var completed = items.count - pending.count
        var failures: [DiagnosticFailure: Int] = [:]
        progress(completed)
        // Bounded parallelism also limits the number of external decoders and
        // open files when reading a large directory from a mechanical USB disk.
        try await withThrowingTaskGroup(of: ReadResult.self) { group in
            var next = 0
            func enqueue() {
                let (item, id) = pending[next]
                next += 1
                group.addTask {
                    try Task.checkCancellation()
                    do {
                        let tags = try await reader(item.url, cache, item.sidecar)
                        return .success(Change(id: id, item: item, tags: tags))
                    } catch Metadata.Failure.noAudio where item.url.pathExtension.lowercased() == "mp4" {
                        return .ignored // Video containers in a music directory.
                    } catch {
                        try Task.checkCancellation()
                        // A bad audio file is recoverable. A missing file means
                        // the filesystem changed underneath the running scan.
                        guard FileManager.default.isReadableFile(atPath: item.url.path) else { throw interrupted }
                        return .failed(error is Metadata.Failure ? .decoding : .classify(error))
                    }
                }
            }
            for _ in 0..<min(3, pending.count) { enqueue() }
            for try await result in group {
                switch result {
                case .success(let change):
                    batch.changes.append(change)
                    let item = change.item
                    if let old = byPath[item.path], old.visible, old.identity == item.identity,
                       old.signature.prefix(while: { $0 != "|" }) == item.signature.prefix(while: { $0 != "|" }) {
                        batch.artworkOnly.insert(change.id)
                    }
                case .failed(let reason):
                    batch.errors += 1
                    failures[reason, default: 0] += 1
                case .ignored: break
                }
                completed += 1
                if completed % 16 == 0 || completed == items.count { progress(completed) }
                if next < pending.count { enqueue() }
            }
        }
        for (reason, count) in failures {
            trace.failed(.read, failure: reason, metrics: [.count: count])
        }
        for folder in folders {
            try Task.checkCancellation()
            guard try Stamp(folder.url) == folder.stamp else { throw interrupted }
        }
        try batch.validate(source)
        // A failed tag read never removes that track: its path is still in
        // 'paths'. Confirm absent files independently before hiding their rows.
        for track in previous where track.visible && !paths.contains(track.path) && !reused.contains(track.id) {
            try Task.checkCancellation()
            var info = stat()
            let path = root.appendingPathComponent(track.path).path
            if lstat(path, &info) == 0 {
                guard (info.st_mode & S_IFMT) != S_IFREG else { throw interrupted }
            } else if errno != ENOENT && errno != ENOTDIR {
                throw interrupted
            }
            batch.missing.append(track.id)
        }
        return batch
    }
}
