import RiffvelioDiagnostics
import AppKit
import CryptoKit
import RiffvelioLocalization
import Foundation

struct UpdateRelease: Decodable, Equatable {
    let tag_name: String
    let body: String?
    let html_url: URL
    let assets: [Asset]

    struct Asset: Decodable, Equatable {
        let name: String
        let browser_download_url: URL
        let digest: String?
        let size: Int
    }

    var version: String? { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : nil }

    var archive: Asset? {
        guard let version else { return nil }
        return assets.first { $0.name == "Riffvelio-v\(version)-macos-arm64.zip" }
    }
}

enum UpdateError: Error, DiagnosticClassifiedError {
    case response, version, archive, checksum, installation

    var diagnosticFailure: DiagnosticFailure {
        switch self {
        case .response, .version, .archive: return .invalidResponse
        case .checksum: return .corrupted
        case .installation: return .storage
        }
    }
}

enum UpdateVersion {
    static func components(_ value: String) -> [Int]? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let major = Int(parts[0]), let minor = Int(parts[1]), let patch = Int(parts[2]) else { return nil }
        return [major, minor, patch]
    }

    static func isNewer(_ candidate: String, than current: String) throws -> Bool {
        guard let a = components(candidate), let b = components(current) else { throw UpdateError.version }
        return b.lexicographicallyPrecedes(a)
    }
}

@MainActor
final class AppUpdater: ObservableObject {
    enum Phase: Equatable {
        case idle, checking, current, available(UpdateRelease), downloading, verifying, preparing, failed
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var refreshFailed = false
    @Published private(set) var downloadProgress = 0.0
    private var checkID: UUID?
    private let checkTimeout: Duration
    private let session: URLSession
    private let endpoint = URL(string: "https://api.github.com/repos/kanefron5/riffvelio/releases/latest")!

    init(session: URLSession = .shared, checkTimeout: Duration = .seconds(15)) {
        self.session = session
        self.checkTimeout = checkTimeout
    }

    func check(current: String) async {
        guard !isInstalling else { return }
        let trace = Diagnostics.shared.begin(.updates)
        var stage = DiagnosticStage.request
        let id = UUID()
        checkID = id
        refreshFailed = false
        defer { if checkID == id { checkID = nil } }
        let hasResult: Bool
        switch phase {
        case .available, .current: hasResult = true
        default: hasResult = false
        }
        if !hasResult { phase = .checking }
        do {
            var request = URLRequest(url: endpoint)
            request.timeoutInterval = 15
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Riffvelio/\(current)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await Self.fetch(request, session: session, timeout: checkTimeout, trace: trace)
            guard checkID == id, !Task.isCancelled else { return }
            stage = .response
            let status = (response as? HTTPURLResponse)?.statusCode
            guard status == 200 else {
                trace.failed(.response, failure: status == nil ? .invalidResponse : .http, metrics: [.code: status ?? 0])
                throw UpdateError.response
            }
            stage = .decode
            let release = try trace.run(.decode) { try JSONDecoder().decode(UpdateRelease.self, from: data) }
            stage = .validate
            guard let version = release.version else { throw UpdateError.version }
            let result: Phase = try UpdateVersion.isNewer(version, than: current) ? .available(release) : .current
            Diagnostics.shared.log(.info, .updateChecked)
            if !isInstalling && phase != result { phase = result }
        } catch {
            guard checkID == id, !isInstalling else { return }
            trace.failed(stage, error: error)
            if Task.isCancelled {
                if !hasResult { phase = .idle }
                return
            }
            Diagnostics.shared.log(.warning, .updateFailed, failure: .classify(error))
            if hasResult { refreshFailed = true }
            else { phase = .failed }
        }
    }

    nonisolated private static func fetch(_ request: URLRequest, session: URLSession,
                                          timeout: Duration, trace: DiagnosticTrace) async throws -> (Data, URLResponse) {
        try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
            group.addTask { try await Diagnostics.shared.request(request, session: session, service: .updates, trace: trace) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw URLError(.cancelled) }
            return result
        }
    }

    private var isInstalling: Bool { phase == .downloading || phase == .verifying || phase == .preparing }

    func install(_ release: UpdateRelease, prepareToQuit: @MainActor () async -> Void) async {
        guard !isInstalling else { return }
        let trace = Diagnostics.shared.begin(.updates)
        var stage = DiagnosticStage.validate
        downloadProgress = 0
        refreshFailed = false
        phase = .downloading
        var workspace: URL?
        do {
            #if !arch(arm64)
            throw UpdateError.archive
            #else
            guard let asset = release.archive, let version = release.version,
                  UpdateVersion.components(version) != nil,
                  asset.browser_download_url.scheme == "https",
                  asset.browser_download_url.host == "github.com",
                  asset.browser_download_url.path.hasPrefix("/kanefron5/riffvelio/releases/download/"),
                  let digest = asset.digest, digest.hasPrefix("sha256:"), digest.count == 71,
                  asset.size > 0 else { throw UpdateError.archive }
            let app = Bundle.main.bundleURL
            guard app.pathExtension == "app", Bundle.main.bundleIdentifier == "dev.zabolotskikh.Riffvelio",
                  FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path),
                  let helper = Bundle.module.url(forResource: "install-update", withExtension: "sh", subdirectory: "Assets")
            else { throw UpdateError.installation }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("RiffvelioUpdate-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            workspace = dir
            let archive = dir.appendingPathComponent("update.zip")
            stage = .request
            let progress = UpdateDownload(trace: trace) { [weak self] received in
                let fraction = Self.downloadFraction(received: received, total: Int64(asset.size))
                Task { @MainActor in
                    guard let self, self.phase == .downloading else { return }
                    self.downloadProgress = max(self.downloadProgress, fraction)
                }
            }
            try await progress.save(from: asset.browser_download_url, to: archive, configuration: session.configuration)
            downloadProgress = 1
            phase = .verifying
            stage = .validate
            let expected = digest.lowercased()
            let actual = try await Task.detached { try Self.sha256(archive) }.value
            let size = try archive.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard actual == expected, size == asset.size else { throw UpdateError.checksum }
            stage = .install
            let script = dir.appendingPathComponent("install-update.sh")
            try FileManager.default.copyItem(at: helper, to: script)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [script.path, dir.path, app.path, version, String(ProcessInfo.processInfo.processIdentifier), L("update.install.failed"), L("update.quit.failed")]
            try process.run()
            phase = .preparing
            await prepareToQuit()
            exit(EXIT_SUCCESS)
            #endif
        } catch {
            trace.failed(stage, error: error)
            if let workspace { try? FileManager.default.removeItem(at: workspace) }
            phase = .failed
        }
    }

    nonisolated static func downloadFraction(received: Int64, total: Int64) -> Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(received) / Double(total)))
    }

    nonisolated static func sha256(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty { hash.update(data: data) }
        return "sha256:" + hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// Delegate-based tasks deliver byte counts. The async download convenience API
// does not deliver download delegate callbacks on all macOS versions.
final class UpdateDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Int64) -> Void
    private let trace: DiagnosticTrace
    private var destination: URL?
    private var continuation: CheckedContinuation<Void, Error>?
    private var result: Result<Void, Error>?

    init(trace: DiagnosticTrace = Diagnostics.shared.begin(.updates), onProgress: @escaping @Sendable (Int64) -> Void) {
        self.trace = trace
        self.onProgress = onProgress
    }

    func save(from url: URL, to destination: URL, configuration: URLSessionConfiguration) async throws {
        self.destination = destination
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        onProgress(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        result = Result {
            let status = (downloadTask.response as? HTTPURLResponse)?.statusCode
            guard status == 200 else {
                trace.failed(.response, failure: status == nil ? .invalidResponse : .http, metrics: [.code: status ?? 0])
                throw UpdateError.response
            }
            guard let destination else { throw UpdateError.installation }
            // The temporary URL is valid only during this callback.
            try FileManager.default.moveItem(at: location, to: destination)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { continuation?.resume(throwing: error) }
        else { continuation?.resume(with: result ?? .failure(UpdateError.response)) }
        continuation = nil
        session.finishTasksAndInvalidate()
    }
}
