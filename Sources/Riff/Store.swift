import SwiftUI
import AppKit
import Observation

enum Panel { case queue, nowPlaying }
enum Dialog: Identifiable {
    case newPlaylist([String]), rename(Playlist), delete(Playlist), remove(Source)
    var id: String {
        switch self {
        case .newPlaylist: return "new"
        case .rename(let list): return "rename" + list.id
        case .delete(let list): return "delete" + list.id
        case .remove(let source): return "remove" + source.id
        }
    }
}

@Observable @MainActor
final class Store {
    let player: Player
    let directory: URL
    let account = NSUserName()
    private let library: Library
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
    var lyrics: String?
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

    private func configurePlayer() {
        player.autoContinue = recommendations && continuation
    }

    func radio(_ track: Track) {
        guard recommendations, !resetting else { return }
        if !paused && progress.running { refreshAudio(priorityID: track.id) }
        player.radio(track)
    }

    private func refreshAudio(priorityID: String? = nil) {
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

    @ObservationIgnored private var lastSave: Task<Void,Never>?
    @ObservationIgnored private var libraryWrite: Task<Void,Never>?
    @ObservationIgnored private var toastTask: Task<Void,Never>?
    @ObservationIgnored private var observations: [NSObjectProtocol] = []
    @ObservationIgnored private var monitoring: Task<Void,Never>?
    @ObservationIgnored private var reloadID = 0
    @ObservationIgnored private var scanTasks: [String:Task<Void,Never>] = [:]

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

    func artURL(_ key: String?) -> URL? {
        key.map { directory.appendingPathComponent("Artwork", isDirectory: true).appendingPathComponent($0) }
    }

    func file(_ t: Track, verifyVolume: Bool = false) -> URL? {
        let latest = catalog.byID[t.id] ?? t
        guard let source = sources.first(where: { $0.id == latest.sourceID && $0.online }) else { return nil }
        // A mount notification may arrive just after the user presses Play.
        let root = verifyVolume ? LibraryVolumes.resolve(source) : URL(fileURLWithPath: source.path, isDirectory: true)
        return root?.appendingPathComponent(latest.path)
    }
    func offline(_ t: Track) -> Bool { !sources.contains { $0.id == t.sourceID && $0.online } }
    func liked(_ t: Track) -> Bool { catalog.byID[t.id]?.liked != nil }

    func go(_ destination: Page) {
        showingLyrics = false
        guard destination != page else { return }
        back.append(page)
        if back.count > 150 { back.removeFirst() }
        forward.removeAll()
        page = destination
    }
    func goBack() {
        if showingLyrics { showingLyrics = false; return }
        if let p = back.popLast() { forward.append(page); page = p }
    }
    func goForward() {
        if let p = forward.popLast() {
            showingLyrics = false
            back.append(page)
            page = p
        }
    }
    func focusSearch() { searchFocus += 1 }
    func show(_ p: Panel) {
        showingLyrics = false
        withAnimation(.easeOut(duration: 0.18)) { panel = panel == p ? nil : p }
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
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                      NSWorkspace.didRenameVolumeNotification, NSWorkspace.didWakeNotification] {
            observations.append(center.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.checkVolumes() }
            })
        }
        scanAutomatic()
        monitoring = Task { [weak self] in
            var next = Date().addingTimeInterval(600)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(12)) } catch { break }
                await self?.checkVolumes()
                if Date() >= next {
                    self?.scanAutomatic()
                    next = Date().addingTimeInterval(600)
                }
            }
        }
    }

    func shutdown() async {
        closing = true
        audioTask?.cancel()
        monitoring?.cancel()
        for token in observations { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        for task in scanTasks.values { task.cancel() }
        player.shutdown()
        await audioTask?.value
        await lastSave?.value
        await libraryWrite?.value
    }

    @ObservationIgnored private var loadedHistory = false
    @ObservationIgnored private var deletedListens = Set<String>()

    func deleteListens(_ ids: Set<String>) {
        let previous = lastSave
        lastSave = Task {
            await previous?.value
            do {
                try await library.deleteListens(ids)
                deletedListens.formUnion(ids)
                listens.removeAll { ids.contains($0.id) }
                updateWeights()
            } catch { alert = error.localizedDescription }
        }
    }

    private func record(_ event: Listen) {
        guard !deletedListens.contains(event.id) else { return }
        if let index = listens.firstIndex(where: { $0.id == event.id }) {
            listens[index] = event
        } else {
            listens.insert(event, at: 0)
        }
        updateWeights()
        let previous = lastSave
        lastSave = Task {
            await previous?.value
            // Deletion may have completed while this checkpoint was queued.
            guard !deletedListens.contains(event.id) else { return }
            do { try await library.record(event) }
            catch { alert = error.localizedDescription }
        }
    }

    private func reload(index: Bool = true) async throws {
        reloadID += 1
        let revision = reloadID
        let state = try await library.snapshot()
        var next = await Task.detached(priority: .userInitiated) { Catalog(state.tracks, state.playlists) }.value
        guard revision == reloadID else { return }
        next.albumArtistsOnly = albumArtistsOnly
        catalog = next
        let changed = sources != state.sources
        sources = state.sources
        if index || changed { refreshAudio(priorityID: player.current?.id) }
        if !loadedHistory {
            let current = Set(listens.map(\.id))
            listens += state.listens.filter { !current.contains($0.id) }
            loadedHistory = true
            player.restore(catalog: catalog.byID, history: listens, recommendations: recommendations)
        }
        updateWeights()
        player.refreshAvailability()
    }

    private func updateWeights() {
        guard loadedHistory else { return }
        refreshWeightLog()
    }

    private func checkVolumes() async {
        do {
            let found = try await library.refreshSources()
            if found != sources {
                for s in found where !s.online && sources.contains(where: { $0.id == s.id && $0.online }) {
                    scanTasks[s.id]?.cancel()
                    message("«\(s.name)» отключена. Медиатека сохранена.")
                }
                sources = found
                refreshAudio()
                player.refreshAvailability()
            } else if player.waiting {
                player.refreshAvailability()
            }
        } catch { message(error.localizedDescription) }
    }

    func pickFolder() {
        let picker = NSOpenPanel()
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = true
        picker.canCreateDirectories = false
        picker.title = "Добавить папки с музыкой"
        picker.prompt = "Добавить"
        picker.message = "Выберите папки на Mac или внешнем диске. Riff проверит и вложенные папки."
        let checkbox = NSButton(checkboxWithTitle: "Обновлять при запуске и каждые 10 минут", target: nil, action: nil)
        checkbox.state = .on
        checkbox.sizeToFit()
        let box = NSView(frame: NSRect(x: 0, y: 0, width: checkbox.frame.width + 16, height: 36))
        checkbox.setFrameOrigin(.init(x: 8, y: 8))
        box.addSubview(checkbox)
        picker.accessoryView = box
        picker.isAccessoryViewDisclosed = true
        picker.begin { [weak self] result in
            guard result == .OK else { return }
            self?.addFolders(picker.urls, automatic: checkbox.state == .on)
        }
    }

    func addFolders(_ urls: [URL], automatic: Bool) {
        go(.settings)
        Task {
            for url in urls {
                do {
                    let source = try await library.add(url, automatic: automatic)
                    try await reload()
                    scan(source.id)
                } catch { alert = error.localizedDescription }
            }
        }
    }

    func scanAll() { for s in sources where s.online { scan(s.id) } }
    private func scanAutomatic() {
        for s in sources where s.automatic && s.online { scan(s.id) }
    }
    func scan(_ id: String) {
        guard scans[id] == nil else { return }
        scans[id] = 0
        report[id] = nil
        scanTasks[id] = Task { [self] in
            defer { scans[id] = nil; scanTasks[id] = nil }
            do {
                let failures = try await library.scan(id) { n in
                    Task { @MainActor [weak self] in if self?.scans[id] != nil { self?.scans[id] = n } }
                }
                try await reload()
                if failures > 0 { report[id] = "Не удалось прочитать файлов: \(failures)" }
                else if page == .settings { message("Медиатека обновлена") }
            } catch {
                if !Task.isCancelled { report[id] = error.localizedDescription }
                await checkVolumes()
            }
        }
    }
    func cancelScan(_ id: String) { scanTasks[id]?.cancel() }

    // Serialize writes so two quick edits to the same playlist cannot race.
    private func edit(_ body: @escaping @MainActor (Library) async throws -> Void) {
        let previous = libraryWrite
        libraryWrite = Task {
            await previous?.value
            do { try await body(library); try await reload(index: false) }
            catch { alert = error.localizedDescription }
        }
    }

    func automatic(_ source: Source, enabled: Bool) {
        edit { db in try await db.setAutomatic(source.id, enabled) }
    }
    func remove(_ source: Source) {
        edit { db in try await db.removeSource(source.id) }
    }
    func favorite(_ t: Track) {
        edit { db in
            let add = !self.liked(t)
            try await db.like(t.id, add)
            self.message(add ? "Добавлено в любимые треки" : "Удалено из любимых треков")
        }
    }
    func create(_ name: String, with trackIDs: [String]) {
        edit { db in
            let id = try await db.createPlaylist(name)
            if !trackIDs.isEmpty { try await db.setTracks(id, trackIDs) }
            self.go(.playlist(id))
        }
    }
    func append(_ tracks: [Track], to list: Playlist) {
        edit { db in
            guard let ids = self.catalog.playlists.first(where: { $0.id == list.id })?.trackIDs else { return }
            let present = Set(ids)
            let additions = tracks.map(\.id).filter { !present.contains($0) }
            try await db.setTracks(list.id, ids + additions)
            self.message("Добавлено в «\(list.name)» • " + trackCount(additions.count))
        }
    }
    func rename(_ list: Playlist, to name: String) {
        edit { db in try await db.renamePlaylist(list.id, name) }
    }
    func delete(_ list: Playlist) {
        edit { db in
            try await db.deletePlaylist(list.id)
            if self.page == .playlist(list.id) { self.go(.home) }
            self.back.removeAll { $0 == .playlist(list.id) }
            self.forward.removeAll { $0 == .playlist(list.id) }
        }
    }
    func change(_ t: Track, in list: Playlist, move: Int? = nil) {
        edit { db in
            guard var ids = self.catalog.playlists.first(where: { $0.id == list.id })?.trackIDs else { return }
            if let i = ids.firstIndex(of: t.id) {
                if let move {
                    guard ids.indices.contains(i+move) else { return }
                    ids.swapAt(i,i+move)
                } else { ids.remove(at: i) }
            } else { ids.append(t.id) }
            try await db.setTracks(list.id, ids)
            if move == nil { self.message(ids.contains(t.id) ? "Добавлено в «\(list.name)»" : "Удалено из «\(list.name)»") }
        }
    }
    func togglePlayback() {
        if player.current != nil || !player.queue.isEmpty { player.toggle() }
        else if !catalog.tracks.isEmpty { player.play(catalog.tracks, at: 0) }
        else { pickFolder() }
    }
}

extension Store {
    var canScanSources: Bool {
        sources.contains { $0.online && scans[$0.id] == nil }
    }

    func refreshWeightLog() {
        if weightLog.enabled { weightLog.update(catalog, listens) }
    }

    func weightEntries(current: Bool, query: String) -> [WeightLog.Entry] {
        let entries = current ? WeightLog.contributions(catalog, listens) : weightLog.changes
        return entries.filter { $0.matches(query) }
    }
}
