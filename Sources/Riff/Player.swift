import AVFAudio
import Combine
import Foundation

@MainActor
final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    var resolve: (Track) -> URL? = { _ in nil }
    var artworkURL: (Track) -> URL? = { _ in nil }
    var onListen: (Listen) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }

    @Published private var lineup = PlayerQueue()
    var current: Track? { lineup.current }
    var queue: [Track] { lineup.tracks }
    var index: Int { lineup.index }
    var shuffled: Bool { lineup.shuffled }

    @Published private(set) var repeatMode: RepeatMode
    @Published private(set) var playing = false
    @Published private(set) var waiting = false
    @Published private(set) var loading = false
    @Published private(set) var willResume = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private var level: Double
    var volume: Double {
        get { level }
        set {
            level = newValue.isFinite ? min(1, max(0, newValue)) : 0
            if level > 0 { audibleLevel = level }
            audio?.player.volume = Float(level)
            defaults.set(level, forKey: "player.volume")
        }
    }

    private let defaults: UserDefaults
    private var audibleLevel = 0.75
    private var audio: PlayerAudio?
    private var decoder: PlayerDecoder?
    private var sourceURL: URL?
    private var ticker: Task<Void, Never>?
    private var session: PlayerSession?
    private var lastPlayedID: String?
    private var heardInQueue: Set<String> = []
    private var remote: PlayerRemote?

    init(systemIntegration: Bool = true, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        repeatMode = RepeatMode(rawValue: defaults.string(forKey: "player.repeat") ?? "") ?? .off
        let saved = defaults.object(forKey: "player.volume") as? Double ?? 0.75
        level = min(1, max(0, saved))
        super.init()
        if volume > 0 { audibleLevel = volume }
        if defaults.bool(forKey: "player.shuffle") { lineup.toggleShuffle() }
        if systemIntegration { remote = PlayerRemote() }
    }

    func play(_ tracks: [Track], at position: Int) {
        guard tracks.indices.contains(position) else { return }
        endSession()
        heardInQueue.removeAll()
        lineup.replace(with: tracks, at: position)
        startSelection(automatically: true)
    }

    func play(at position: Int) {
        guard queue.indices.contains(position) else { return }
        endSession()
        lineup.select(position)
        startSelection(automatically: true)
    }

    func enqueue(_ track: Track) {
        let wasEmpty = queue.isEmpty
        lineup.append(track)
        if wasEmpty { startSelection(automatically: false) }
        else { remote?.publish(self) }
    }

    func remove(at position: Int) {
        guard queue.indices.contains(position) else { return }
        let replacing = index == position
        let resume = willResume
        if replacing { endSession() }
        lineup.remove(at: position)
        if queue.isEmpty { heardInQueue.removeAll() }
        if replacing { startSelection(automatically: resume) }
        else { remote?.publish(self) }
    }

    func toggle() {
        if willResume { pause() } else { resume() }
    }

    func resume() {
        guard let track = current, !playing else { return }
        willResume = true
        guard let url = resolve(track) else { waitForSource(); return }
        waiting = false
        if sourceURL != url { releaseFile() }
        if let audio { start(audio) }
        else if !loading { load(url) }
    }

    func pause() {
        willResume = false
        pauseAudio()
        remote?.publish(self)
    }

    func next() { advance(automatic: false) }

    func previous() {
        guard current != nil else { return }
        if elapsed > 3 { seek(0); return }
        if index > 0 { play(at: index - 1) }
        else if repeatMode == .all { play(at: queue.count - 1) }
        else { seek(0) }
    }

    func seek(_ seconds: Double) {
        guard current != nil, seconds.isFinite, duration > 0 else { return }
        checkpoint()
        elapsed = min(max(0, seconds), max(0, duration - 0.01))
        if let player = audio?.player {
            player.currentTime = elapsed
            elapsed = max(0, min(duration, player.currentTime))
        }
        session?.rebase(to: elapsed)
        remote?.publish(self)
    }

    func toggleShuffle() {
        lineup.toggleShuffle()
        defaults.set(shuffled, forKey: "player.shuffle")
        remote?.publish(self)
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        defaults.set(repeatMode.rawValue, forKey: "player.repeat")
    }

    func toggleMute() {
        volume = volume > 0 ? 0 : audibleLevel
    }

    /// The library resolves a track only on the correct volume. A drive can
    /// return under a different mount point, so never reuse a stale file handle.
    func refreshAvailability() {
        guard let track = current else { return }
        guard let url = resolve(track) else { waitForSource(); return }
        guard waiting || (sourceURL != nil && sourceURL != url) else { return }
        releaseFile()
        waiting = false
        if willResume { load(url) }
        else { remote?.publish(self) }
    }

    func shutdown() {
        endSession()
        remote?.clear()
        remote = nil
    }

    private func advance(automatic: Bool) {
        guard current != nil else { return }
        let next = lineup.nextIndex(repeating: repeatMode, automatic: automatic)
        endSession()
        if next == nil { heardInQueue.removeAll() }
        lineup.select(next ?? 0)
        startSelection(automatically: next != nil)
    }

    private func startSelection(automatically: Bool) {
        elapsed = 0
        duration = current?.duration ?? 0
        if automatically { resume() }
        else { remote?.publish(self) }
    }

    private func load(_ url: URL, convert: Bool = false) {
        let worker = PlayerDecoder()
        decoder = worker
        sourceURL = url
        loading = true
        // Process.waitUntilExit and potentially slow reads on USB never block UI.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try worker.open(url, convert: convert) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.decoder === worker else { return }
                self.decoder = nil
                self.loading = false
                guard let track = self.current, let resolved = self.resolve(track) else {
                    self.waitForSource()
                    return
                }
                guard resolved == url else { self.refreshAvailability(); return }
                switch result {
                case let .success(file):
                    self.audio = file
                    file.player.delegate = self
                    self.duration = file.player.duration
                    self.elapsed = min(self.elapsed, max(0, self.duration - 0.01))
                    file.player.currentTime = self.elapsed
                    if self.willResume { self.start(file) }
                    else { self.remote?.publish(self) }
                case let .failure(error):
                    if !FileManager.default.fileExists(atPath: url.path) { self.waitForSource() }
                    else { self.fail(error.localizedDescription) }
                }
            }
        }
    }

    private func start(_ file: PlayerAudio) {
        guard let track = current else { return }
        file.player.volume = Float(volume)
        guard file.player.play() else { decodingFailed(); return }
        if session == nil {
            let repeated = lastPlayedID == track.id || (repeatMode == .all && heardInQueue.contains(track.id))
            session = PlayerSession(trackID: track.id, position: elapsed, repeated: repeated)
        } else {
            session?.rebase(to: elapsed)
        }
        playing = true
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
                guard let self, self.playing else { return }
                self.checkpoint(force: false)
            }
        }
        remote?.publish(self)
    }

    private func checkpoint(force: Bool = true, completed: Bool = false) {
        if playing, let player = audio?.player {
            let time = completed ? duration : player.currentTime
            if time.isFinite, time >= elapsed {
                elapsed = min(time, duration)
                session?.sample(elapsed)
            }
        }
        if let listen = session?.checkpoint(force: force) {
            lastPlayedID = listen.trackID
            heardInQueue.insert(listen.trackID)
            onListen(listen)
        }
    }

    private func pauseAudio() {
        ticker?.cancel()
        ticker = nil
        guard playing else { return }
        audio?.player.pause()
        checkpoint()
        playing = false
    }

    private func releaseFile() {
        pauseAudio()
        decoder?.cancel()
        decoder = nil
        loading = false
        sourceURL = nil
        audio?.player.delegate = nil
        audio?.player.stop()
        audio = nil
    }

    private func endSession() {
        releaseFile()
        session = nil
        willResume = false
        waiting = false
    }

    private func waitForSource() {
        guard !waiting else { return }
        releaseFile()
        waiting = true
        remote?.publish(self)
    }

    private func decodingFailed() {
        guard let track = current, let url = resolve(track), FileManager.default.fileExists(atPath: url.path) else {
            waitForSource()
            return
        }
        if audio?.converted == false, AudioTools.url("ffmpeg") != nil {
            releaseFile()
            load(url, convert: true)
        } else {
            fail("Проверьте аудиофайл и устройство вывода звука.")
        }
    }

    private func fail(_ message: String) {
        releaseFile()
        willResume = false
        remote?.publish(self)
        onError("Не удалось воспроизвести «\(current?.title ?? "")». \(message)")
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard player === audio?.player, playing else { return }
        guard let track = current, let url = resolve(track), FileManager.default.fileExists(atPath: url.path) else {
            waitForSource()
            return
        }
        guard flag else { decodingFailed(); return }
        checkpoint(completed: true)
        advance(automatic: true)
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        guard player === audio?.player else { return }
        decodingFailed()
    }
}
