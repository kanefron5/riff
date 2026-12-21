import Foundation
import Observation
import RiffDomain
import RiffPlayback

@Observable @MainActor
package final class Store {
    package let player: Player
    package let directory: URL
    package let account = NSUserName()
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
    package var listens: [Listen] = [] {
        didSet { historyRevision = UUID() }
    }
    package var scans: [String:Int] = [:]
    package var report: [String:String] = [:]
    package var dialog: Dialog?
    package var alert: String?
    package var toast: String?
    package var page: Page = .home
    package var back: [Page] = []
    package var forward: [Page] = []
    package var query = ""
    package var searchFocus = 0
    package var panel: Panel?
    package var collapsed = false
    package var wide = false
    package var lyrics: SongLyrics?
    package var showingLyrics = false
    package var currentID: String?
    package var isPlaying = false
    package var ready = false
    package var recommendations = UserDefaults.standard.bool(forKey: "mix.enabled") {
        didSet {
            UserDefaults.standard.set(recommendations, forKey: "mix.enabled")
            if !recommendations {
                if page == .profile { page = .history }
                player.stopMix()
                ranker = library.makeRanker()
            }
            refreshAudio()
        }
    }
    package var continuation = UserDefaults.standard.bool(forKey: "mix.auto") {
        didSet {
            UserDefaults.standard.set(continuation, forKey: "mix.auto")
            configurePlayer()
        }
    }
    package var paused = UserDefaults.standard.bool(forKey: "mix.paused") {
        didSet {
            UserDefaults.standard.set(paused, forKey: "mix.paused")
            refreshAudio()
        }
    }
    package func albumVectors() async throws -> [String: [Float]] {
        guard recommendations else { return [:] }
        return try await library.albumVectors()
    }

    package func profileVectors(ids: Set<String>) async throws -> [String: [Float]] {
        try await library.profileVectors(ids: ids)
    }

    @ObservationIgnored var loudnessTask: Task<Void, Never>?
    package var showGainIndicator = UserDefaults.standard.bool(forKey: "developer.showGain") {
        didSet { UserDefaults.standard.set(showGainIndicator, forKey: "developer.showGain") }
    }
    package var loudnessStatus = ""
    package var normalization = UserDefaults.standard.bool(forKey: "player.normalize") {
        didSet {
            UserDefaults.standard.set(normalization, forKey: "player.normalize")
            refreshLoudness()
        }
    }

    package var progress = AudioProgress()
    package var resetting = false
    @ObservationIgnored private var ranker: any TrackRanking
    @ObservationIgnored private var audioTask: Task<Void,Never>?
    @ObservationIgnored private var audioRevision = 0
    @ObservationIgnored var closing = false
    let scanning = ScanState()
    let writes = LibraryState()
    @ObservationIgnored private var toastTask: Task<Void,Never>?

    package init(library: any LibraryRepository, systemIntegration: Bool = true) {
        self.library = library
        directory = library.directory
        ranker = library.makeRanker()
        player = Player(systemIntegration: systemIntegration)
        player.resumeDirectory = directory
        player.resolve = { [weak self] track in self?.file(track, verifyVolume: true) }
        player.suggest = { [weak self] mode, recent in
            await self?.recommendationsFor(mode, recent: recent, limit: 1).first
        }
        player.radioTracks = { [weak self] seed, recent in
            await self?.recommendationsFor(.radio(seed.id), recent: recent, limit: 24) ?? []
        }
        player.onListen = { [weak self] event in self?.record(event) }
        player.onError = { [weak self] message in self?.alert = message }
        player.artworkURL = { [weak self] track in self?.artURL(track.artwork) }
    }

    package func storageUsage() async -> StorageUsage? { await library.storageUsage() }

    package func message(_ text: String) {
        toastTask?.cancel()
        toast = text
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { toast = nil }
        }
    }

    package func start() async {
        guard !ready else { return }
        ready = true
        do {
            sources = try await library.refreshSources()
            try await reload()
        } catch { alert = error.localizedDescription }
        startMonitoring()
    }

    package func shutdown() async {
        closing = true
        loudnessTask?.cancel()
        await loudnessTask?.value
        audioTask?.cancel()
        stopMonitoring()
        player.shutdown()
        await audioTask?.value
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

    package func radio(_ track: Track) {
        guard recommendations, !resetting else { return }
        if !paused && progress.running { refreshAudio(priorityID: track.id) }
        if panel != .queue { show(.queue) }
        player.radio(track)
    }

    package func refreshAudio(priorityID: String? = nil) {
        configurePlayer()
        audioRevision += 1
        let previous = audioTask
        previous?.cancel()
        progress.running = false
        guard recommendations, !closing, !resetting else { return }
        audioTask = Task(priority: .background) { [weak self, library, catalog, sources, paused] in
            await previous?.value
            guard !Task.isCancelled else { return }
            if paused {
                do {
                    let progress = try await library.indexProgress()
                    if !Task.isCancelled {
                        self?.progress = progress
                    }
                } catch { self?.progress.error = error.localizedDescription }
                return
            }
            await library.index(catalog: catalog, sources: sources, priorityID: priorityID) { [weak self] value in
                guard !Task.isCancelled else { return }
                if value.indexed != self?.progress.indexed { self?.audioRevision += 1 }
                self?.progress = value
            }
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
                ranker = library.makeRanker()
            } catch { alert = error.localizedDescription }
            resetting = false
            paused = !rebuild
        }
    }

    private func recommendationsFor(_ mode: Mix, recent: [Track], limit: Int) async -> [Track] {
        guard recommendations, !resetting else { return [] }
        do {
            let result = try await ranker.ranked(mode, limit: limit, directory: directory, revision: audioRevision,
                catalog: catalog, sources: sources, history: listens, recent: recent, discover: player.discoveryDue)
            let available = result.filter { !offline($0) && catalog.byID[$0.id] != nil }
            if !available.isEmpty { return available }
            if !Task.isCancelled {
                message("Нет доступных треков для подбора. Проверьте индекс рекомендаций в настройках.")
            }
        } catch { if !Task.isCancelled { message(error.localizedDescription) } }
        return []
    }
}
