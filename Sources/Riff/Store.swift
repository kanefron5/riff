import SwiftUI
import AppKit
import Observation

@Observable @MainActor
final class Store {
    let player: Player
    let directory: URL
    let account = NSUserName()
    let library: Library
    let weightLog = WeightLog()
    var catalog = Catalog()
    var albumArtistsOnly = UserDefaults.standard.bool(forKey: "library.albumArtistsOnly") {
        didSet {
            UserDefaults.standard.set(albumArtistsOnly, forKey: "library.albumArtistsOnly")
            catalog.albumArtistsOnly = albumArtistsOnly
        }
    }
    var sources: [Source] = []
    private(set) var historyRevision = UUID()
    var listens: [Listen] = [] {
        didSet { historyRevision = UUID() }
    }
    var scans: [String:Int] = [:]
    var report: [String:String] = [:]
    var dialog: Dialog?
    var alert: String?
    var toast: String?
    var page: Page = .home
    var back: [Page] = []
    var forward: [Page] = []
    var query = ""
    var searchFocus = 0
    var panel: Panel?
    var collapsed = false
    var wide = false
    var lyrics: SongLyrics?
    var showingLyrics = false
    var currentID: String?
    var isPlaying = false
    var ready = false
    var recommendations = UserDefaults.standard.bool(forKey: "mix.enabled") {
        didSet {
            UserDefaults.standard.set(recommendations, forKey: "mix.enabled")
            if !recommendations {
                player.stopMix()
                ranker = Ranker()
            }
            refreshAudio()
        }
    }
    var continuation = UserDefaults.standard.bool(forKey: "mix.auto") {
        didSet {
            UserDefaults.standard.set(continuation, forKey: "mix.auto")
            configurePlayer()
        }
    }
    var paused = UserDefaults.standard.bool(forKey: "mix.paused") {
        didSet {
            UserDefaults.standard.set(paused, forKey: "mix.paused")
            refreshAudio()
        }
    }
    var progress = AudioProgress()
    var resetting = false
    @ObservationIgnored private var ranker = Ranker()
    @ObservationIgnored private var audioTask: Task<Void,Never>?
    @ObservationIgnored private var audioRevision = 0
    @ObservationIgnored private var closing = false
    let scanning = ScanState()
    let writes = LibraryState()
    @ObservationIgnored private var toastTask: Task<Void,Never>?

    init(directory: URL, systemIntegration: Bool = true) throws {
        self.directory = directory
        library = try Library(directory: directory)
        player = Player(systemIntegration: systemIntegration)
        player.resumeDirectory = directory
        player.resolve = { [weak self] track in self?.file(track, verifyVolume: true) }
        player.suggest = { [weak self] mode, recent in
            await self?.recommendation(mode, recent: recent)
        }
        player.onListen = { [weak self] event in self?.record(event) }
        player.onError = { [weak self] message in self?.alert = message }
        player.artworkURL = { [weak self] track in self?.artURL(track.artwork) }
    }

    func message(_ text: String) {
        toastTask?.cancel()
        toast = text
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { toast = nil }
        }
    }

    func start() async {
        guard !ready else { return }
        ready = true
        do {
            sources = try await library.refreshSources()
            try await reload()
        } catch { alert = error.localizedDescription }
        startMonitoring()
    }

    func shutdown() async {
        closing = true
        audioTask?.cancel()
        stopMonitoring()
        player.shutdown()
        await audioTask?.value
        await finishWrites()
    }

    func togglePlayback() {
        if player.current != nil || !player.queue.isEmpty { player.toggle() }
        else if !catalog.tracks.isEmpty { player.play(catalog.tracks, at: 0) }
        else { pickFolder() }
    }
}

extension Store {
    private func configurePlayer() {
        player.autoContinue = recommendations && continuation
    }

    func radio(_ track: Track) {
        guard recommendations, !resetting else { return }
        if !paused && progress.running { refreshAudio(priorityID: track.id) }
        player.radio(track)
    }

    func refreshAudio(priorityID: String? = nil) {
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
                    let items = try await library.indexItems()
                    if !Task.isCancelled {
                        self?.progress = AudioProgress(total: items.count, indexed: items.filter(\.ready).count)
                    }
                } catch { self?.progress.error = error.localizedDescription }
                return
            }
            await AudioIndexer.run(library: library, catalog: catalog, sources: sources, priorityID: priorityID) { [weak self] value in
                guard !Task.isCancelled else { return }
                if value.indexed != self?.progress.indexed { self?.audioRevision += 1 }
                self?.progress = value
            }
        }
    }

    func resetAudio(rebuild: Bool) {
        guard !resetting else { return }
        resetting = true
        player.stopMix()
        audioTask?.cancel()
        Task {
            await audioTask?.value
            do {
                try await library.resetAudio()
                progress = AudioProgress()
                ranker = Ranker()
            } catch { alert = error.localizedDescription }
            resetting = false
            paused = !rebuild
        }
    }

    private func recommendation(_ mode: Mix, recent: [Track]) async -> Track? {
        guard recommendations, !resetting else { return nil }
        do {
            let result = try await ranker.next(mode, directory: directory, revision: audioRevision,
                catalog: catalog, sources: sources, history: listens, recent: recent, discover: player.discoveryDue)
            if let result, !offline(result), catalog.byID[result.id] != nil { return result }
            if !Task.isCancelled {
                message("Нет доступных треков для подбора. Проверьте индекс рекомендаций в настройках.")
            }
        } catch { if !Task.isCancelled { message(error.localizedDescription) } }
        return nil
    }
}
