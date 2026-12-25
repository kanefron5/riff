import RiffvelioDiagnostics
import RiffvelioLocalization
import AVFAudio
import AudioSupport
import Combine
import Foundation
import RiffvelioDomain

@MainActor
package final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    package var gains: [String: Double] = [:]
    @Published package var normalizationEnabled = false {
        didSet {
            if oldValue != normalizationEnabled {
                updateVolumes(ramp: playing && overlap == 0 ? 0.4 : 0)
            }
        }
    }

    func gain(_ track: Track?) -> Double? {
        track.flatMap { gains[$0.id] }
    }

    package enum NormalizationState: Equatable {
        case disabled, idle, unmeasured
        case applied(decibels: Double)
    }

    package var normalizationState: NormalizationState {
        guard normalizationEnabled else { return .disabled }
        guard let audio else { return .idle }
        guard audio.gain != nil else { return .unmeasured }
        return .applied(decibels: 20 * log10(audio.effectiveGain(volume: volume, enabled: true)))
    }

    package var resolve: (Track) -> URL? = { _ in nil }
    package var artworkURL: (Track) -> URL? = { _ in nil }
    package var suggest: (Mix, [Track]) async -> Track? = { _,_ in nil }
    package var radioTracks: (Track, [Track]) async -> [Track] = { _, _ in [] }
    package var autoContinue = false {
        didSet {
            if !autoContinue && mix == .continuation { stopMix() }
            else if !autoContinue && mix?.isWave != true && index == queue.count - 1 { cancelFade() }
        }
    }
    @Published package private(set) var mix: Mix?
    let recommendations = Recommendations()
    private var manual = false
    package var discoveryDue: Bool { recommendations.mixProgress == 4 }

    package func stopForQueue() {
        defer { savePlayback() }
        recommendations.suppressContinuation = true
        stopMix()
    }

    package func stopMix() {
        cancelRadio()
        cancelFade()
        recommendations.cancel()
        if mix != nil {
            repeatMode = RepeatMode(rawValue: defaults.string(forKey: "player.repeat") ?? "") ?? .off
        }
        mix = nil
        savePlayback()
    }

    package func wave(discovery: Bool = false) {
        let mode: Mix = discovery ? .waveDiscovery : .wave
        stopMix()
        recommendations.request(mode, suggest: suggest) { [weak self] track in
            if let track { self?.startMix(mode, [track]) }
        }
    }

    private var radioTask: Task<Void, Never>?

    private func cancelRadio() {
        radioTask?.cancel()
        radioTask = nil
    }

    package func radio(_ track: Track) {
        stopMix()
        let mode = Mix.radio(track.id)
        var recent = recommendations.recent
        if recent.last?.id != track.id { recent.append(track) }
        startMix(mode, [track])
        radioTask = Task { [weak self, radioTracks] in
            guard !Task.isCancelled else { return }
            let tracks = await radioTracks(track, recent)
            guard !Task.isCancelled, let self, mix == mode, current?.id == track.id else { return }
            radioTask = nil
            guard !tracks.isEmpty else { return }
            cancelFade()
            lineup.replace(with: [track] + tracks, at: 0)
            remote?.publish(self)
            savePlayback()
        }
    }

    private func startMix(_ mode: Mix, _ tracks: [Track]) {
        defer { savePlayback() }
        if case .radio(let seed) = mode, current?.id == seed, willResume {
            cancelFade()
            recommendations.suppressContinuation = false
            heardInQueue.removeAll()
            lineup.replace(with: tracks, at: 0)
            remote?.publish(self)
        } else {
            play(tracks, at: 0)
        }
        recommendations.accept(mode)
        manual = !mode.isWave
        mix = mode
        repeatMode = .off
    }

    package var onListen: (Listen) -> Void = { _ in }
    package var onError: (String) -> Void = { _ in }

    @Published private(set) var lineup = PlayerQueue()
    package var current: Track? { lineup.current }
    package var queueRevision: UUID { lineup.revision }
    package var queue: [Track] { lineup.tracks }
    package var index: Int { lineup.index }
    package var shuffled: Bool { lineup.shuffled }

    @Published package private(set) var repeatMode: RepeatMode
    @Published package private(set) var playing = false
    @Published package private(set) var waiting = false
    @Published package private(set) var loading = false
    @Published package private(set) var willResume = false
    @Published package private(set) var elapsed: Double = 0
    @Published package private(set) var duration: Double = 0
    @Published private var level: Double
    package var volume: Double {
        get { level }
        set {
            level = newValue.isFinite ? min(1, max(0, newValue)) : 0
            if level > 0 { audibleLevel = level }
            updateVolumes()
            defaults.set(level, forKey: "player.volume")
        }
    }

    @Published private var fadeSeconds: Int
    package var crossfade: Int {
        get { fadeSeconds }
        set {
            fadeSeconds = min(12, max(0, newValue))
            defaults.set(fadeSeconds, forKey: "player.crossfade")
            if fadeSeconds == 0 { cancelFade() }
        }
    }

    let fade = Fade()
    private let persistence = PlayerPersistence()
    package var resumeDirectory: URL? {
        get { persistence.directory }
        set { persistence.directory = newValue }
    }

    private let defaults: UserDefaults
    private var audibleLevel = 0.75
    private let output = PlayerAudioSession()
    private let loadMonitor = PlaybackLoadMonitor()
    var audio: PlayerAudio? { output.audio }
    private var sourceURL: URL? { output.sourceURL }
    private var ticker: Task<Void, Never>?
    private var playbackTrace: DiagnosticTrace?
    private var clockRevision = 0
    private var session: PlayerSession?
    private var lastPlayedID: String?
    private var heardInQueue: Set<String> = []
    private var remote: PlayerRemote?

    package init(systemIntegration: Bool = true, defaults: UserDefaults = .standard) {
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

    package var currentTracks: AnyPublisher<Track?, Never> {
        $lineup.map(\.current).removeDuplicates { $0?.id == $1?.id && $0?.lyricsLookupKey == $1?.lyricsLookupKey }.eraseToAnyPublisher()
    }

    package var waitingStates: AnyPublisher<Bool, Never> {
        $waiting.removeDuplicates().eraseToAnyPublisher()
    }

    package var queueRevisions: AnyPublisher<UUID, Never> {
        $lineup.map(\.revision).removeDuplicates().eraseToAnyPublisher()
    }

    package func queueMatches(_ tracks: [Track]) -> Bool {
        lineup.matches(tracks)
    }

    package func playOrToggle(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        if queueMatches(tracks) { toggle() }
        else { play(tracks, at: shuffled ? tracks.indices.randomElement() ?? 0 : 0) }
    }

    package func play(_ tracks: [Track], at position: Int) {
        guard tracks.indices.contains(position) else { return }
        Diagnostics.shared.log(.info, .playbackLoaded, metrics: [.count: tracks.count])
        stopMix()
        recommendations.suppressContinuation = false
        endSession(skipped: true)
        manual = true
        heardInQueue.removeAll()
        lineup.replace(with: tracks, at: position)
        startSelection(automatically: true)
    }

    package func play(at position: Int) {
        guard queue.indices.contains(position) else { return }
        endSession(skipped: true)
        manual = true
        lineup.select(position)
        startSelection(automatically: true)
    }

    package func enqueue(_ track: Track, next: Bool = false) {
        cancelRadio()
        defer { savePlayback() }
        cancelFade()
        let pending = recommendations.pending && mix != nil
        recommendations.cancel()
        let wasEmpty = queue.isEmpty
        if next { lineup.insertNext(track) }
        else { lineup.append(track, manual: true) }
        if pending && !wasEmpty { play(at: next ? index + 1 : queue.count - 1) }
        else if wasEmpty { startSelection(automatically: false) }
        else { remote?.publish(self) }
    }

    package func moveQueue(from source: Int, to destination: Int) {
        guard lineup.move(from: source, to: destination) else { return }
        cancelFade()
        savePlayback()
        remote?.publish(self)
    }

    package func remove(at position: Int) {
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

    package func toggle() {
        if willResume { pause() } else { resume() }
    }

    package func resume() {
        recommendations.cancel()
        guard let track = current, !playing else { return }
        willResume = true
        Diagnostics.shared.log(.info, .playbackStarted)
        guard let url = resolve(track) else { waitForSource(); return }
        waiting = false
        if sourceURL != url { releaseFile() }
        if let audio { start(audio) }
        else if !loading { load(url) }
    }

    package func pause() {
        defer { savePosition() }
        recommendations.cancel()
        willResume = false
        Diagnostics.shared.log(.info, .playbackPaused)
        pauseAudio()
        remote?.publish(self)
    }

    package func next() { advance(automatic: false) }

    package func previous() {
        guard current != nil else { return }
        if elapsed > 3 { seek(0); return }
        if index > 0 { play(at: index - 1) }
        else if repeatMode == .all { play(at: queue.count - 1) }
        else { seek(0) }
    }

    package func seek(_ seconds: Double) {
        defer { savePosition() }
        guard current != nil, seconds.isFinite, duration > 0 else { return }
        clockRevision &+= 1
        Diagnostics.shared.log(.debug, .playbackSeeked)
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

    package func toggleShuffle() {
        defer { savePlayback() }
        cancelFade()
        lineup.toggleShuffle()
        defaults.set(shuffled, forKey: "player.shuffle")
        remote?.publish(self)
    }

    package func cycleRepeat() {
        defer { savePlayback() }
        cancelFade()
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        defaults.set(repeatMode.rawValue, forKey: "player.repeat")
    }

    package func toggleMute() {
        volume = volume > 0 ? 0 : audibleLevel
    }

    /// The library resolves a track only on the correct volume. A drive can
    /// return under a different mount point, so never reuse a stale file handle.
    package func refreshMetadata(from catalog: [String: Track]) {
        var updated = lineup
        updated.refreshMetadata(from: catalog)
        guard updated.revision != lineup.revision else { return }
        let currentChanged = current?.artwork != updated.current?.artwork
        lineup = updated
        if currentChanged { remote?.publish(self) }
    }

    package func refreshAvailability() {
        guard let track = current else { return }
        guard let url = resolve(track) else { waitForSource(); return }
        guard waiting || (sourceURL != nil && sourceURL != url) else { return }
        releaseFile()
        waiting = false
        if willResume { load(url) }
        else { remote?.publish(self) }
    }

    package func shutdown() {
        pauseAudio()
        savePlayback()
        persistence.close()
        stopMix()
        endSession()
        remote?.clear()
        remote = nil
    }

    private func advance(automatic: Bool) {
        guard current != nil else { return }
        Diagnostics.shared.log(.info, .playbackAdvanced, metrics: [.automatic: automatic ? 1 : 0])
        let next = automatic ? takeIncoming() : nil
        let target = next?.target ?? nextTarget(automatic: automatic)
        endSession(skipped: !automatic)
        manual = false
        switch target {
        case .queued(let position):
            lineup.select(position)
        case .recommendation(let mode):
            guard let next else { requestRecommendation(mode); return }
            appendRecommendation(next.track, mode: mode)
        case nil:
            heardInQueue.removeAll()
            rewindQueue()
            return
        }

        guard let next else { startSelection(automatically: true); return }
        output.attach(next.file, url: next.url, delegate: self)
        duration = next.file.player.duration
        elapsed = next.file.player.currentTime
        willResume = true
        start(next.file, continuing: true)
    }

    private func requestRecommendation(_ mode: Mix) {
        Diagnostics.shared.log(.debug, .recommendationRequested)
        mix = mode
        elapsed = 0
        recommendations.request(mode, current: current, suggest: suggest) { [weak self] track in
            guard let self else { return }
            guard let track, resolve(track) != nil else {
                stopMix()
                rewindQueue()
                return
            }
            appendRecommendation(track, mode: mode)
            startSelection(automatically: true)
        }
    }

    private func rewindQueue() {
        lineup.select(0)
        startSelection(automatically: false)
    }

    private func appendRecommendation(_ track: Track, mode: Mix) {
        if mix != mode { mix = mode }
        if queue.count >= 200 { lineup.remove(at: 0) }
        recommendations.accept(mode)
        lineup.append(track)
        lineup.select(queue.count - 1)
    }

    private func startSelection(automatically: Bool) {
        defer { savePlayback() }
        elapsed = 0
        duration = current?.duration ?? 0
        if automatically { resume() }
        else { remote?.publish(self) }
    }

    private func load(_ url: URL, convert: Bool = false) {
        let trace = Diagnostics.shared.begin(.playback)
        playbackTrace = trace
        loading = true
        // Use the native file player to avoid the scheduled-file rendering path.
        output.load(url, convert: convert, gain: gain(current), streaming: false, trace: trace) { [weak self] result in
            guard let self else { return }
            self.loading = false
            guard let track = self.current, let resolved = self.resolve(track) else {
                self.waitForSource()
                return
            }
            guard resolved == url else { self.refreshAvailability(); return }
            switch result {
            case let .success(file):
                trace.note(.open, outcome: convert ? .fallback : .complete)
                self.output.attach(file, url: url, delegate: self)
                self.duration = file.player.duration
                self.elapsed = min(self.elapsed, max(0, self.duration - 0.01))
                file.player.currentTime = self.elapsed
                if self.willResume { self.start(file) }
                else { self.remote?.publish(self) }
            case let .failure(error):
                Diagnostics.shared.log(.warning, .playbackFailed, failure: .classify(error))
                if !FileManager.default.fileExists(atPath: url.path) { self.waitForSource() }
                else { self.fail(error.localizedDescription) }
            }
        }
    }

    private func start(_ file: PlayerAudio, continuing: Bool = false) {
        defer { savePlayback() }
        guard let track = current else { return }
        updateVolumes()
        if playbackTrace == nil { playbackTrace = Diagnostics.shared.begin(.playback) }
        file.player.observeRender(trace: playbackTrace)
        if !file.player.isPlaying && !file.player.play() {
            playbackTrace?.failed(.play, failure: .unavailable)
            decodingFailed()
            return
        }
        playbackTrace?.note(.play, outcome: .complete)
        resumeIncoming()
        if session == nil {
            let repeated = lastPlayedID == track.id || (repeatMode == .all && heardInQueue.contains(track.id))
            let requested = lineup.consumeManualRequest()
            session = PlayerSession(trackID: track.id, position: continuing ? 0 : elapsed, repeated: repeated, manual: manual || requested)
            recommendations.remember(track)
        } else {
            session?.rebase(to: elapsed)
        }
        playing = true
        loadMonitor.start(trace: playbackTrace)
        ticker?.cancel()
        ticker = Task { [weak self] in
            var lastTick = ProcessInfo.processInfo.systemUptime
            var lastProgress = lastTick
            var lastElapsed = self?.elapsed ?? 0
            var stalled = false
            var revision = self?.clockRevision ?? 0
            var probe = PlaybackClockProbe(position: lastElapsed, uptime: lastTick)
            while !Task.isCancelled {
                let interval = self?.tickInterval ?? 250_000_000
                do { try await Task.sleep(nanoseconds: interval) } catch { return }
                guard let self, self.playing else { return }
                let now = ProcessInfo.processInfo.systemUptime
                let delay = max(0, now - lastTick - Double(interval) / 1_000_000_000)
                if delay >= 0.2 {
                    self.loadMonitor.mark()
                    Diagnostics.shared.log(.warning, .playbackTickDelayed,
                                           metrics: [.durationMS: Int((now - lastTick) * 1000), .schedulerDelayMS: Int(delay * 1000)],
                                           trace: self.playbackTrace, stage: .render)
                }
                lastTick = now
                self.checkpoint(force: false)
                if revision != self.clockRevision {
                    revision = self.clockRevision
                    probe = PlaybackClockProbe(position: self.elapsed, uptime: now)
                } else if let gap = probe.sample(position: self.elapsed, uptime: now), gap < 800, !stalled {
                    self.loadMonitor.mark()
                    Diagnostics.shared.log(.warning, .playbackClockGap, metrics: [.durationMS: gap],
                                           trace: self.playbackTrace, stage: .render)
                }
                if abs(self.elapsed - lastElapsed) > 0.02 {
                    lastElapsed = self.elapsed
                    lastProgress = now
                    if stalled {
                        Diagnostics.shared.log(.info, .playbackClockResumed, trace: self.playbackTrace, stage: .render)
                        stalled = false
                    }
                } else if now - lastProgress > 1.5 && !stalled {
                    self.loadMonitor.mark()
                    Diagnostics.shared.log(.warning, .playbackStalled, trace: self.playbackTrace, stage: .render)
                    stalled = true
                }
                if self.elapsed - self.persistence.savedPosition >= 1 { self.savePosition() }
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
        loadMonitor.stop()
        ticker?.cancel()
        ticker = nil
        guard playing else { return }
        pauseIncoming()
        audio?.player.pause()
        checkpoint()
        playing = false
    }

    private func releaseFile() {
        cancelFade()
        pauseAudio()
        output.releaseFile()
        playbackTrace = nil
        loading = false
    }

    private func endSession(skipped: Bool = false) {
        cancelRadio()
        recommendations.cancel()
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
        Diagnostics.shared.log(.warning, .playbackWaiting, failure: .unavailable)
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
            fail(L("check.the.audio.file.and"))
        }
    }

    private func fail(_ message: String) {
        Diagnostics.shared.log(.error, .playbackFailed, failure: .decoding)
        releaseFile()
        willResume = false
        remote?.publish(self)
        onError(L("could.not.play", [String(describing: current?.title ?? ""), String(describing: message)]))
    }

    func streamFinished(_ player: PlaybackFile) {
        guard player === audio?.player, playing else { return }
        finishCurrentPlayback(success: true)
    }

    func streamRecoveryFailed(_ player: PlaybackFile) {
        guard player === audio?.player, playing else { return }
        Diagnostics.shared.log(.warning, .playbackFailed, failure: .unavailable)
        decodingFailed()
    }

    package func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard audio?.player.matches(player) == true, playing else { return }
        finishCurrentPlayback(success: flag)
    }

    private func finishCurrentPlayback(success: Bool) {
        guard let track = current, let url = resolve(track), FileManager.default.fileExists(atPath: url.path) else {
            waitForSource()
            return
        }
        guard success else { decodingFailed(); return }
        checkpoint(completed: true)
        advance(automatic: true)
    }

    package func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        guard audio?.player.matches(player) == true else { return }
        decodingFailed()
    }
}

extension Player {
    private func savePosition() {
        persistence.savePosition(elapsed)
    }

    private func savePlayback() {
        guard resumeDirectory != nil else { return }
        guard current != nil else { persistence.save(nil); return }
        persistence.save(.init(
            revision: UUID(), queue: lineup.snapshot, mix: mix,
            mixProgress: recommendations.mixProgress, recent: recommendations.recent.map(\.id),
            manual: manual, suppressContinuation: recommendations.suppressContinuation,
            repeatMode: repeatMode, elapsed: elapsed, listenID: session?.listen.id
        ))
    }

    package func restore(catalog: [String: Track], history: [Listen], recommendations enabled: Bool) {
        guard current == nil, let (state, restored, time) = persistence.load(catalog: catalog),
              let track = restored.current else { return }
        lineup = restored
        duration = track.duration
        elapsed = time
        manual = state.manual
        recommendations.suppressContinuation = state.suppressContinuation
        recommendations.mixProgress = state.mixProgress ?? 0
        recommendations.recent = state.recent.compactMap { catalog[$0] }
        if enabled && (state.mix != .continuation || autoContinue) {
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
