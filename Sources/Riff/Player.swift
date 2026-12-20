import AVFAudio
import Combine
import Foundation

@MainActor
final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    var resolve: (Track) -> URL? = { _ in nil }
    var artworkURL: (Track) -> URL? = { _ in nil }
    var suggest: (Mix, [Track]) async -> Track? = { _,_ in nil }
    var autoContinue = false {
        didSet {
            if !autoContinue && mix == .continuation { stopMix() }
            else if !autoContinue && mix == nil && index == queue.count - 1 { cancelFade() }
        }
    }
    @Published private(set) var mix: Mix?
    private var selection: Task<Void,Never>?
    private var suppressContinuation = false
    private var manual = false
    private var recent = [Track]()
    private var mixProgress = 0
    var discoveryDue: Bool { mixProgress == 4 }

    // Count accepted recommendations only. Crossfade preparation can be cancelled.
    private func acceptedRecommendation(_ mode: Mix) {
        if mode == .wave || mode == .continuation {
            mixProgress = (mixProgress + 1) % 5
        }
    }


    func stopForQueue() {
        defer { savePlayback() }
        suppressContinuation = true
        stopMix()
    }

    func stopMix() {
        cancelFade()
        selection?.cancel()
        selection = nil
        if let mix, mix != .continuation {
            repeatMode = RepeatMode(rawValue: defaults.string(forKey: "player.repeat") ?? "") ?? .off
        }
        mix = nil
        savePlayback()
    }

    func wave() {
        stopMix()
        selection = Task {
            guard let track = await suggest(.wave, recent), !Task.isCancelled else { return }
            startMix(.wave, track)
        }
    }

    func radio(_ track: Track) {
        startMix(.radio(track.id), track)
    }

    private func startMix(_ mode: Mix, _ track: Track) {
        defer { savePlayback() }
        play([track], at: 0)
        acceptedRecommendation(mode)
        manual = mode != .wave
        mix = mode
        repeatMode = .off
    }

    var onListen: (Listen) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }

    @Published private var lineup = PlayerQueue()
    var current: Track? { lineup.current }
    var queueRevision: UUID { lineup.revision }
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
            updateVolumes()
            defaults.set(level, forKey: "player.volume")
        }
    }

    @Published private var fadeSeconds: Int
    var crossfade: Int {
        get { fadeSeconds }
        set {
            fadeSeconds = min(12, max(0, newValue))
            defaults.set(fadeSeconds, forKey: "player.crossfade")
            if fadeSeconds == 0 { cancelFade() }
        }
    }

    private var preparation: Task<Void, Never>?
    private var preloader: PlayerDecoder?
    private var incoming: (track: Track, url: URL, file: PlayerAudio, mode: Mix?)?
    private(set) var overlap: Double = 0

    var resumeDirectory: URL?
    private let writer = DispatchQueue(label: "Riff.playback", qos: .utility)
    private var revision: UUID?
    private var savedPosition = 0.0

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
        fadeSeconds = min(12, max(0, defaults.integer(forKey: "player.crossfade")))
        repeatMode = RepeatMode(rawValue: defaults.string(forKey: "player.repeat") ?? "") ?? .off
        let saved = defaults.object(forKey: "player.volume") as? Double ?? 0.75
        level = min(1, max(0, saved))
        super.init()
        if volume > 0 { audibleLevel = volume }
        if defaults.bool(forKey: "player.shuffle") { lineup.toggleShuffle() }
        if systemIntegration { remote = PlayerRemote() }
    }

    func queueMatches(_ tracks: [Track]) -> Bool {
        lineup.matches(tracks)
    }

    func playOrToggle(_ tracks: [Track], current: Bool) {
        if current { toggle() }
        else { play(tracks, at: shuffled ? tracks.indices.randomElement() ?? 0 : 0) }
    }

    func play(_ tracks: [Track], at position: Int) {
        guard tracks.indices.contains(position) else { return }
        stopMix()
        suppressContinuation = false
        endSession(skipped: true)
        manual = true
        heardInQueue.removeAll()
        lineup.replace(with: tracks, at: position)
        startSelection(automatically: true)
    }

    func play(at position: Int) {
        guard queue.indices.contains(position) else { return }
        endSession(skipped: true)
        manual = true
        lineup.select(position)
        startSelection(automatically: true)
    }

    func enqueue(_ track: Track, next: Bool = false) {
        defer { savePlayback() }
        cancelFade()
        let pending = selection != nil && mix != nil
        selection?.cancel()
        selection = nil
        let wasEmpty = queue.isEmpty
        if next { lineup.insertNext(track) }
        else { lineup.append(track, manual: true) }
        if pending && !wasEmpty { play(at: next ? index + 1 : queue.count - 1) }
        else if wasEmpty { startSelection(automatically: false) }
        else { remote?.publish(self) }
    }

    func remove(at position: Int) {
        defer { savePlayback() }
        guard queue.indices.contains(position) else { return }
        cancelFade()
        let replacing = index == position
        let resume = willResume
        if replacing { endSession(); manual = false }
        lineup.remove(at: position)
        if queue.isEmpty { stopMix(); heardInQueue.removeAll() }
        if replacing { startSelection(automatically: resume) }
        else { remote?.publish(self) }
    }

    func toggle() {
        if willResume { pause() } else { resume() }
    }

    func resume() {
        selection?.cancel()
        selection = nil
        guard let track = current, !playing else { return }
        willResume = true
        guard let url = resolve(track) else { waitForSource(); return }
        waiting = false
        if sourceURL != url { releaseFile() }
        if let audio { start(audio) }
        else if !loading { load(url) }
    }

    func pause() {
        defer { savePosition() }
        selection?.cancel()
        selection = nil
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
        defer { savePosition() }
        guard current != nil, seconds.isFinite, duration > 0 else { return }
        cancelFade()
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
        defer { savePlayback() }
        cancelFade()
        lineup.toggleShuffle()
        defaults.set(shuffled, forKey: "player.shuffle")
        remote?.publish(self)
    }

    func cycleRepeat() {
        defer { savePlayback() }
        cancelFade()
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
        pauseAudio()
        savePlayback()
        writer.sync {}
        resumeDirectory = nil
        stopMix()
        endSession()
        remote?.clear()
        remote = nil
    }

    private func advance(automatic: Bool) {
        guard current != nil else { return }
        let next = lineup.nextIndex(repeating: repeatMode, automatic: automatic)
        endSession(skipped: !automatic)
        manual = false
        if next == nil, repeatMode == .off, let mode = mix ?? (autoContinue && !suppressContinuation ? Mix.continuation : nil) {
            mix = mode
            elapsed = 0
            var context = recent
            if let current, context.last?.id != current.id { context.append(current) }
            selection = Task {
                let recommendation = await suggest(mode, context)
                guard !Task.isCancelled else { return }
                selection = nil
                guard let track = recommendation, resolve(track) != nil else {
                    stopMix()
                    lineup.select(0)
                    startSelection(automatically: false)
                    return
                }
                if queue.count >= 200 { lineup.remove(at: 0) }
                acceptedRecommendation(mode)
                lineup.append(track)
                lineup.select(queue.count - 1)
                startSelection(automatically: true)
            }
            return
        }
        if next == nil { heardInQueue.removeAll() }
        lineup.select(next ?? 0)
        startSelection(automatically: next != nil)
    }

    private func startSelection(automatically: Bool) {
        defer { savePlayback() }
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

    private func start(_ file: PlayerAudio, continuing: Bool = false) {
        defer { savePlayback() }
        guard let track = current else { return }
        updateVolumes()
        if !file.player.isPlaying && !file.player.play() { decodingFailed(); return }
        if overlap > 0, incoming?.file.player.play() != true { cancelFade() }
        if session == nil {
            let repeated = lastPlayedID == track.id || (repeatMode == .all && heardInQueue.contains(track.id))
            let requested = lineup.consumeManualRequest()
            session = PlayerSession(trackID: track.id, position: continuing ? 0 : elapsed, repeated: repeated, manual: manual || requested)
            recent.append(track)
            if recent.count > 64 { recent.removeFirst() }
        } else {
            session?.rebase(to: elapsed)
        }
        playing = true
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: self?.tickInterval ?? 250_000_000) } catch { return }
                guard let self, self.playing else { return }
                self.checkpoint(force: false)
                if self.elapsed - self.savedPosition >= 1 { self.savePosition() }
                self.tickFade()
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
        incoming?.file.player.pause()
        audio?.player.pause()
        checkpoint()
        playing = false
    }

    private func releaseFile() {
        cancelFade()
        pauseAudio()
        decoder?.cancel()
        decoder = nil
        loading = false
        sourceURL = nil
        audio?.player.delegate = nil
        audio?.player.stop()
        audio = nil
    }

    private func endSession(skipped: Bool = false) {
        selection?.cancel()
        selection = nil
        releaseFile()
        if skipped, var event = session?.listen, event.seconds > 0, event.seconds < duration * 0.6 {
            event.skipped = true
            onListen(event)
        }
        session = nil
        willResume = false
        waiting = false
    }

    private func waitForSource() {
        defer { savePosition() }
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
        if overlap > 0, let next = incoming, next.file.player.isPlaying, resolve(next.track) == next.url {
            incoming = nil
            endSession()
            manual = false
            if let mode = next.mode {
                mix = mode
                if queue.count >= 200 { lineup.remove(at: 0) }
                acceptedRecommendation(mode)
                lineup.append(next.track)
                lineup.select(queue.count - 1)
            } else if let position = lineup.nextIndex(repeating: repeatMode, automatic: true) {
                lineup.select(position)
            }
            audio = next.file
            sourceURL = next.url
            next.file.player.delegate = self
            duration = next.file.player.duration
            elapsed = next.file.player.currentTime
            willResume = true
            start(next.file, continuing: true)
        } else {
            advance(automatic: true)
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        guard player === audio?.player else { return }
        decodingFailed()
    }
}

extension Player {
    private func cancelFade() {
        preparation?.cancel()
        preparation = nil
        preloader?.cancel()
        preloader = nil
        incoming?.file.player.stop()
        incoming = nil
        overlap = 0
        updateVolumes()
    }

    private func updateVolumes() {
        let fraction = overlap > 0 ? min(1, max(0, 1 - (duration - elapsed) / overlap)) : 0
        audio?.player.volume = Float(volume * (1 - fraction))
        incoming?.file.player.volume = Float(volume * fraction)
    }

    private var tickInterval: UInt64 {
        if overlap > 0 { return 20_000_000 }
        if crossfade > 0 && duration - elapsed <= Double(crossfade) + 1 { return 50_000_000 }
        return 250_000_000
    }

    private func tickFade() {
        if overlap > 0 {
            if incoming?.file.player.isPlaying == true { updateVolumes() }
            else { cancelFade() }
            return
        }
        let remaining = duration - elapsed
        guard crossfade > 0, remaining > 0, remaining <= Double(crossfade) + 5 else { return }
        if preparation == nil {
            let position = lineup.nextIndex(repeating: repeatMode, automatic: true)
            guard position != index else { return }
            let queued = position.map { queue[$0] }
            let mode = queued == nil ? mix ?? (autoContinue && !suppressContinuation ? Mix.continuation : nil) : nil
            guard queued != nil || mode != nil else { return }
            let worker = PlayerDecoder()
            preloader = worker
            preparation = Task {
                let candidate: Track?
                if let mode { candidate = await suggest(mode, recent) }
                else { candidate = queued }
                guard !Task.isCancelled, let track = candidate, let url = resolve(track) else { return }
                let file = await Task.detached(priority: .userInitiated) {
                    try? worker.open(url)
                }.value
                guard !Task.isCancelled, let file else { return }
                incoming = (track, url, file, mode)
            }
        }
        guard let incoming else { return }
        let player = incoming.file.player
        guard remaining <= min(Double(crossfade), duration / 2, player.duration / 2),
              resolve(incoming.track) == incoming.url else { return }
        player.volume = 0
        guard player.play() else { self.incoming = nil; return }
        overlap = remaining
        updateVolumes()
    }
}

extension Player {
    private struct Playback: Codable {
        let revision: UUID
        let queue: PlayerQueue.Snapshot
        let mix: Mix?
        let mixProgress: Int?
        let recent: [String]
        let manual: Bool
        let suppressContinuation: Bool
        let repeatMode: RepeatMode
        let elapsed: Double
        let listenID: String?
    }

    private struct Position: Codable {
        let revision: UUID
        let elapsed: Double
    }

    // Only the small cursor changes during playback. A stale cursor must
    // never apply to a different occurrence, even for duplicate tracks.
    private func savePosition() {
        guard let directory = resumeDirectory, let revision else { return }
        savedPosition = elapsed
        let position = Position(revision: revision, elapsed: elapsed)
        writer.async {
            try? JSONEncoder().encode(position).write(to: directory.appendingPathComponent("Position.json"), options: .atomic)
        }
    }

    private func savePlayback() {
        guard let directory = resumeDirectory else { return }
        let url = directory.appendingPathComponent("Playback.json")
        guard current != nil else {
            if revision != nil { writer.async { try? FileManager.default.removeItem(at: url) } }
            revision = nil
            return
        }
        let id = UUID()
        revision = id
        savedPosition = elapsed
        let state = Playback(revision: id, queue: lineup.snapshot, mix: mix, mixProgress: mixProgress, recent: recent.map(\.id),
                             manual: manual, suppressContinuation: suppressContinuation,
                             repeatMode: repeatMode, elapsed: elapsed, listenID: session?.listen.id)
        writer.async {
            try? JSONEncoder().encode(state).write(to: url, options: .atomic)
        }
    }

    func restore(catalog: [String: Track], history: [Listen], recommendations: Bool) {
        guard current == nil, let directory = resumeDirectory else { return }
        func read<T: Decodable>(_ name: String) -> T? {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)) else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }
        guard let state: Playback = read("Playback.json"),
              let restored = PlayerQueue(state.queue, catalog: catalog), let track = restored.current else { return }
        let position: Position? = read("Position.json")
        let time = position.flatMap { $0.revision == state.revision ? $0.elapsed : nil } ?? state.elapsed
        revision = state.revision
        lineup = restored
        duration = track.duration
        elapsed = max(0, duration > 0 ? min(time, max(0, duration - 0.01)) : time)
        savedPosition = elapsed
        manual = state.manual
        suppressContinuation = state.suppressContinuation
        mixProgress = state.mixProgress ?? 0
        recent = state.recent.compactMap { catalog[$0] }
        if recommendations && (state.mix != .continuation || autoContinue) {
            mix = state.mix
            repeatMode = state.repeatMode
        }
        if let id = state.listenID, let event = history.first(where: { $0.id == id && $0.trackID == track.id }) {
            session = PlayerSession(resuming: event, at: elapsed)
            lastPlayedID = track.id
            heardInQueue.insert(track.id)
        }
        waiting = resolve(track) == nil
        remote?.publish(self)
    }
}
