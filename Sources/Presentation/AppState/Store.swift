import RiffvelioDiagnostics
import RiffvelioLocalization
import Combine
import Foundation
import Observation
import RiffvelioDomain
import RiffvelioPlayback

@Observable @MainActor
package final class Store {
    package let isDemo: Bool
    package var fixedDisplayDate: Date?
    package var displayDate: Date { fixedDisplayDate ?? Date() }
    package var requestDemoMode: ((Bool) -> Void)?
    package let player: Player
    package let directory: URL
    package var account: String { isDemo ? "Riffvelio" : NSUserName() }
    let library: any LibraryRepository
    package let weightLog = WeightLog()
    package var catalog = Catalog()
    package var albumArtistsOnly = UserDefaults.standard.bool(forKey: "library.albumArtistsOnly") {
        didSet {
            UserDefaults.standard.set(albumArtistsOnly, forKey: "library.albumArtistsOnly")
            catalog.albumArtistsOnly = albumArtistsOnly
        }
    }
    package var sources: [Source] = []
    package private(set) var historyRevision = UUID()
    @ObservationIgnored var listeningProgress: ListeningProgress?
    package var listens: [Listen] = [] {
        didSet {
            historyRevision = UUID()
            listeningProgress = nil
        }
    }
    package var scans: [String:Int] = [:]
    package var report: [String:String] = [:]
    package var dialog: Dialog?
    package var alert: String?
    package var toast: String?
    package private(set) var toastUndo: (() -> Void)?
    package var navigation = NavigationEntry(.home)
    package var page: Page { navigation.page }
    package var back: [NavigationEntry] = []
    package var forward: [NavigationEntry] = []
    package var query = "" {
        didSet { if page == .search { navigation.searchQuery = query } }
    }
    package var searchFocus = 0
    package var panel: Panel?
    package var collapsed = false
    package var wide = false
    package var lyrics: SongLyrics?
    package var showingLyrics = false
    package private(set) var currentID: String?
    package private(set) var playerWaiting = false
    package internal(set) var currentFileAvailable = false
    @ObservationIgnored var lyricsTrackID: String?
    @ObservationIgnored var lyricsLookupKey: LyricsLookupKey?
    @ObservationIgnored var lyricsTask: Task<Void, Never>?
    package private(set) var isPlaying = false
    private var queueRevision = UUID()
    @ObservationIgnored private var playbackSubscriptions = Set<AnyCancellable>()

    package func isPlayingCollection(_ tracks: [Track]) -> Bool {
        // Observe edits to the queue even when the current song stays the same.
        _ = queueRevision
        return isPlaying && player.queueMatches(tracks)
    }

    package enum LibraryLaunchState {
        case loading, loaded, failed
    }
    package private(set) var libraryLaunchState: LibraryLaunchState = .loading
    @ObservationIgnored private var started = false
    package var releaseDiscoveryEnabled = UserDefaults.standard.bool(forKey: "online.releaseDiscovery") {
        didSet { UserDefaults.standard.set(releaseDiscoveryEnabled, forKey: "online.releaseDiscovery"); Diagnostics.shared.log(.info, .settingsChanged) }
    }
    package var releaseSearchYears = ReleaseSearchDepth.validated(
        UserDefaults.standard.integer(forKey: "releases.searchYears")
    ) {
        didSet {
            let valid = ReleaseSearchDepth.validated(releaseSearchYears)
            if releaseSearchYears != valid { releaseSearchYears = valid }
            UserDefaults.standard.set(valid, forKey: "releases.searchYears")
        }
    }
    package var recommendations = UserDefaults.standard.bool(forKey: "mix.enabled") {
        didSet {
            UserDefaults.standard.set(recommendations, forKey: "mix.enabled"); Diagnostics.shared.log(.info, .settingsChanged)
            if !recommendations {
                if page == .profile { navigation.page = .history }
                player.stopMix()
                Task { [library] in await library.releaseVectors() }
            }
            refreshAudio()
        }
    }
    package var continuation = UserDefaults.standard.bool(forKey: "mix.auto") {
        didSet {
            UserDefaults.standard.set(continuation, forKey: "mix.auto"); Diagnostics.shared.log(.info, .settingsChanged)
            configurePlayer()
        }
    }
    package var paused = UserDefaults.standard.bool(forKey: "mix.paused") {
        didSet {
            UserDefaults.standard.set(paused, forKey: "mix.paused"); Diagnostics.shared.log(.info, .settingsChanged)
            refreshAudio()
        }
    }
    package func albumVectors() async throws -> [String: [Float]] {
        guard recommendations, !resetting else { return [:] }
        return try await library.recommendationVectors()
    }

    package func profileVectors(ids: Set<String>) async throws -> [String: [Float]] {
        if isDemo {
            // Stable example vectors give the demo profile distinct sound groups.
            let genres = Set(catalog.tracks.map(\.genre)).sorted()
            return Dictionary(uniqueKeysWithValues: ids.compactMap { id in
                guard let track = catalog.byID[id], let index = genres.firstIndex(of: track.genre) else { return nil }
                var vector = Array(repeating: Float.zero, count: 1280)
                vector[index] = 1
                return (id, vector)
            })
        }
        return try await library.profileVectors(ids: ids)
    }

    package var onlineLyricSearch = UserDefaults.standard.bool(forKey: "developer.onlineLyricSearch") {
        didSet { UserDefaults.standard.set(onlineLyricSearch, forKey: "developer.onlineLyricSearch"); Diagnostics.shared.log(.info, .settingsChanged) }
    }
    package var onlineLyricsEnabled = UserDefaults.standard.bool(forKey: "online.lyricsEnabled") {
        didSet {
            UserDefaults.standard.set(onlineLyricsEnabled, forKey: "online.lyricsEnabled"); Diagnostics.shared.log(.info, .settingsChanged)
            guard oldValue != onlineLyricsEnabled else { return }
            lyricsTask?.cancel()
            lyricsTask = nil
            syncPlayerLyrics(player.current)
        }
    }
    package func localLyricIDs(_ query: String) async throws -> [String] { try await library.searchLyrics(query) }
    package func remoteLyricHits(_ query: String) async throws -> [LyricSearchHit] {
        guard onlineLyricSearch, !isDemo else { throw CancellationError() }
        return try await library.onlineLyricSearch(query)
    }
    package var showGainIndicator = UserDefaults.standard.bool(forKey: "developer.showGain") {
        didSet { UserDefaults.standard.set(showGainIndicator, forKey: "developer.showGain") }
    }
    package var loudnessStatus = ""
    package var normalization = UserDefaults.standard.bool(forKey: "player.normalize") {
        didSet {
            UserDefaults.standard.set(normalization, forKey: "player.normalize"); Diagnostics.shared.log(.info, .settingsChanged)
            refreshAudio()
        }
    }

    final class RadioWait {
        let id: String
        let signal = AsyncStream<Void>.makeStream()
        init(_ id: String) { self.id = id }
    }

    var radioWait: RadioWait?
    package var analyzingRadioID: String? { radioWait?.id }
    @ObservationIgnored var pendingAnalysisIDs = Set<String>()
    package var progress = AudioProgress()
    package var resetting = false
    private let ranker: any TrackRanking
    @ObservationIgnored private var audioTask: Task<Void,Never>?
    package internal(set) var audioRevision = 0
    @ObservationIgnored var closing = false
    let scanning = ScanState()
    let writes = LibraryState()
    @ObservationIgnored private var toastTask: Task<Void,Never>?

    package init(library: any LibraryRepository, systemIntegration: Bool = true, demo: Bool = false) {
        isDemo = demo
        self.library = library
        directory = library.directory
        ranker = library.makeRanker()
        let demoDefaults = ProcessInfo.processInfo.environment["RIFFVELIO_GOLDEN_DEFAULTS"] ?? "Riffvelio.Demo"
        player = Player(systemIntegration: systemIntegration, defaults: demo ? (UserDefaults(suiteName: demoDefaults) ?? .standard) : .standard)
        player.currentTracks.sink { [weak self] track in
            self?.currentID = track?.id
            self?.syncPlayerLyrics(track)
        }.store(in: &playbackSubscriptions)
        player.waitingStates.sink { [weak self] waiting in
            guard let self else { return }
            self.playerWaiting = waiting
            self.syncPlayerLyrics(self.player.current)
        }.store(in: &playbackSubscriptions)
        player.queueRevisions.sink { [weak self] in self?.queueRevision = $0 }
            .store(in: &playbackSubscriptions)
        player.$willResume.removeDuplicates().sink { [weak self] in self?.isPlaying = $0 }
            .store(in: &playbackSubscriptions)
        player.resumeDirectory = directory
        player.resolve = { [weak self] track in self?.file(track, verifyVolume: true) }
        player.suggest = { [weak self] mode, recent in
            await self?.recommendationsFor(mode, recent: recent, limit: 1).first
        }
        player.radioTracks = { [weak self] seed, recent in
            await self?.radioSelection(seed, recent: recent) ?? []
        }
        player.onListen = { [weak self] event in self?.record(event) }
        player.onError = { [weak self] message in self?.alert = message }
        player.artworkURL = { [weak self] track in self?.artURL(track.artwork) }
    }

    package func storageUsage() async -> StorageUsage? { await library.storageUsage() }

    package func message(_ text: String, undo: (() -> Void)? = nil) {
        toastTask?.cancel()
        toastUndo = undo
        toast = text
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { toast = nil; toastUndo = nil }
        }
    }

    package func undoMessage() {
        let action = toastUndo
        toastTask?.cancel()
        toast = nil
        toastUndo = nil
        action?()
    }

    package func start() async {
        guard !started else { return }
        started = true
        do {
            try await reload()
            libraryLaunchState = .loaded
        } catch {
            libraryLaunchState = .failed
            alert = error.localizedDescription
        }
        startMonitoring()
    }

    package func shutdown() async {
        closing = true
        lyricsTask?.cancel()
        audioTask?.cancel()
        stopMonitoring()
        player.shutdown()
        await audioTask?.value
        await finishWrites()
    }

    // Background analysis can wait on external decoders. Cancel it before
    // updating, then flush user writes without waiting for decoder shutdown.
    package func prepareForUpdate() async {
        closing = true
        lyricsTask?.cancel()
        audioTask?.cancel()
        stopMonitoring()
        player.shutdown()
        await finishWrites()
    }

    package func togglePlayback() {
        if player.current != nil || !player.queue.isEmpty { player.toggle() }
        else if !catalog.tracks.isEmpty { player.play(catalog.tracks, at: 0) }
        else { pickFolder() }
    }
}

extension Store {
    private func configurePlayer() {
        player.autoContinue = recommendations && continuation
    }

    func radioSelection(_ seed: Track, recent: [Track]) async -> [Track] {
        if isDemo {
            return Array(catalog.tracks.filter { $0.id != seed.id && $0.genre == seed.genre }.prefix(24))
        }
        do {
            var state = try await library.radioSeedState(seed.id)
            try Task.checkCancellation()
            if state == .pending && !paused && !offline(seed) {
                let wait = RadioWait(seed.id)
                radioWait = wait
                defer { if radioWait === wait { radioWait = nil } }
                if !pendingAnalysisIDs.contains(seed.id) {
                    // Recheck in case the worker finished while SQLite was answering.
                    state = try await library.radioSeedState(seed.id)
                    try Task.checkCancellation()
                    if state == .pending && !paused { refreshAudio(priorityID: seed.id) }
                }
                if state == .pending && !paused {
                    var iterator = wait.signal.stream.makeAsyncIterator()
                    _ = await iterator.next()
                    try Task.checkCancellation()
                    state = try await library.radioSeedState(seed.id)
                }
            }
            try Task.checkCancellation()
            switch state {
            case .ready:
                return await recommendationsFor(.radio(seed.id), recent: recent, limit: 24)
            case .silent: message(L("the.track.is.silent.choose"))
            case .unavailable: message(L("track.unavailable.for.radio"))
            case .pending:
                if paused { message(L("analysis.paused.resume.it.in")) }
                else if offline(seed) { message(L("connect.the.drive.containing.the")) }
                else { message(L("could.not.analyze.track.for")) }
            }
        } catch { if !Task.isCancelled { message(error.localizedDescription) } }
        return []
    }

    package func radio(_ track: Track) {
        guard recommendations, !resetting else { return }
        if panel != .queue { show(.queue) }
        player.radio(track)
    }

    package func refreshAudio(priorityID: String? = nil) {
        if isDemo {
            configurePlayer()
            return
        }
        if paused { radioWait?.signal.continuation.finish() }
        configurePlayer()
        let previous = audioTask
        previous?.cancel()
        progress.running = false
        player.normalizationEnabled = normalization
        if !normalization {
            player.gains = [:]
            loudnessStatus = ""
        }
        guard !closing, !resetting, normalization || recommendations else { return }
        audioTask = Task(priority: .utility) { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            await self?.runAnalysis(priorityID: priorityID)
        }
    }

    package func resetAudio(rebuild: Bool) {
        guard !resetting else { return }
        resetting = true
        player.stopMix()
        audioTask?.cancel()
        Task {
            await audioTask?.value
            do {
                try await library.resetAudio()
                progress = AudioProgress()
                audioRevision += 1
            } catch { alert = error.localizedDescription }
            resetting = false
            paused = !rebuild
        }
    }

    private func recommendationsFor(_ mode: Mix, recent: [Track], limit: Int) async -> [Track] {
        guard recommendations, !resetting else { return [] }
        if isDemo {
            let excluded = Set(recent.map(\.id))
            return Array(catalog.tracks.filter { !excluded.contains($0.id) }.prefix(limit))
        }
        do {
            let trace = Diagnostics.shared.begin(.recommendations)
            let result = try await trace.run(.rank) {
                try await ranker.ranked(mode, limit: limit, catalog: catalog, sources: sources,
                                        history: listens, recent: recent, discover: player.discoveryDue)
            }
            guard !Task.isCancelled, recommendations, !resetting else { return [] }
            let available = result.filter { !offline($0) && catalog.byID[$0.id] != nil }
            if available.isEmpty { trace.note(.rank, outcome: result.isEmpty ? .empty : .offline) }
            Diagnostics.shared.log(.debug, .recommendationReady, metrics: [.count: available.count])
            if !available.isEmpty { return available }
            if !Task.isCancelled {
                message(L("no.tracks.available.for.selection"))
            }
        } catch {
            Diagnostics.shared.log(.warning, .recommendationFailed, failure: .classify(error))
            if !Task.isCancelled { message(error.localizedDescription) }
        }
        return []
    }
}
