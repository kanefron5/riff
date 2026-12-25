import RiffvelioDiagnostics
import RiffvelioLocalization
import RiffvelioLocalization
import AlbumFeature
import AlbumsFeature
import AppKit
import AppState
import ArtistFeature
import ArtistsFeature
import DialogsFeature
import FavoritesFeature
import ProfileFeature
import HomeFeature
import InspectorFeature
import LyricsFeature
import NavigationFeature
import PlayerFeature
import PlaylistFeature
import PlaylistsFeature
import ReplaysFeature
import RiffvelioData
import RiffvelioDomain
import RiffvelioUI
import SearchFeature
import SettingsFeature
import SidebarFeature
import SwiftUI
import TracksFeature

@MainActor
final class RiffvelioDelegate: NSObject, NSApplicationDelegate {
    var store: Store?
    weak var mainWindow: NSWindow?
    private let audioDiagnostics = AudioDiagnosticsMonitor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Diagnostics.shared.log(.info, .appStarted, environment: .current())
        audioDiagnostics.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            mainWindow?.makeKeyAndOrderFront(nil)
        }
        return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        audioDiagnostics.stop()
        Diagnostics.shared.log(.info, .appStopping)
        guard let store else { return .terminateNow }
        Task {
            await store.shutdown()
            Diagnostics.shared.flush()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@MainActor
final class StoreHost: ObservableObject {
    @Published var store: Store?
    @Published var failure = ""
    private var switching = false
    private var directory: URL?
    private var integrate = true

    init() {
        do {
            if Bundle.main.bundleIdentifier == "dev.zabolotskikh.Riffvelio" {
                let defaults = UserDefaults.standard
                if defaults.object(forKey: "migration.fromRiff.completed") == nil {
                    let old = defaults.persistentDomain(forName: "local.riff.desktop") ?? [:]
                    for (key, value) in old where defaults.object(forKey: key) == nil {
                        defaults.set(value, forKey: key)
                    }
                    defaults.set(true, forKey: "migration.fromRiff.completed")
                }
            }
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true)
            // Keep the existing library and its security-scoped bookmarks in place.
            let legacy = support.appendingPathComponent("Riff", isDirectory: true)
            var directory = FileManager.default.fileExists(atPath: legacy.path)
                ? legacy : support.appendingPathComponent("Riffvelio", isDirectory: true)
            #if DEBUG
            if let path = ProcessInfo.processInfo.environment["RIFFVELIO_TEST_DATA"] {
                directory = URL(fileURLWithPath: path, isDirectory: true)
                integrate = false
            }
            #endif
            self.directory = directory
            #if DEBUG
            if ProcessInfo.processInfo.environment["RIFFVELIO_SWIPE_DEMO"] == "1",
               ProcessInfo.processInfo.environment["RIFFVELIO_TEST_DATA"] != nil {
                let library = try Library(directory: directory)
                Task {
                    do {
                        try await library.prepareDemo()
                        install(Store(library: library, systemIntegration: false, demo: true))
                    } catch { Diagnostics.shared.log(.error, .appFailed, failure: .classify(error)); failure = error.localizedDescription }
                }
                return
            }
            if ProcessInfo.processInfo.environment["RIFFVELIO_WINDOW_GOLDENS"] != nil {
                let library = try Library(directory: directory)
                Task {
                    do {
                        try await library.prepareDemo(now: GoldenWindowCapture.date)
                        install(Store(library: library, systemIntegration: false, demo: true))
                    } catch {
                        FileHandle.standardError.write(Data(error.localizedDescription.utf8))
                        exit(1)
                    }
                }
                return
            }
            #endif
            install(try Store(library: Library(directory: directory), systemIntegration: integrate))
        } catch { failure = error.localizedDescription }
    }

    private func install(_ next: Store) {
        next.requestDemoMode = { [weak self] enabled in self?.switchDemo(enabled) }
        store = next
    }

    private func switchDemo(_ enabled: Bool) {
        guard !switching, let old = store, old.isDemo != enabled, let directory else { return }
        switching = true
        Task {
            defer { switching = false }
            do {
                let location = enabled ? directory.appendingPathComponent("Demo", isDirectory: true) : directory
                let library = try Library(directory: location)
                if enabled { try await library.prepareDemo() }
                await old.shutdown()
                let next = Store(library: library, systemIntegration: integrate, demo: enabled)
                next.go(.settings)
                await next.start()
                install(next)
            } catch { old.alert = error.localizedDescription }
        }
    }
}

@MainActor
final class SystemAppearanceObserver: ObservableObject {
    @Published private(set) var isDark: Bool
    private var observation: NSKeyValueObservation?

    init() {
        let app = NSApplication.shared
        isDark = Self.isDarkAppearance(app.effectiveAppearance)
        observation = app.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
    }

    private static func isDarkAppearance(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func refresh() {
        let next = Self.isDarkAppearance(NSApplication.shared.effectiveAppearance)
        if isDark != next { isDark = next }
    }
}

@main
struct RiffvelioApp: App {
    @NSApplicationDelegateAdaptor(RiffvelioDelegate.self) var delegate
    @StateObject private var host = StoreHost()
    @StateObject private var systemAppearance = SystemAppearanceObserver()
    @State private var modalState = RiffvelioModalState()
    @AppStorage(RiffvelioAppearance.themeKey) private var theme = RiffvelioAppearance.Theme.system.rawValue
    private var selectedTheme: RiffvelioAppearance.Theme { RiffvelioAppearance.selectedTheme(theme: theme) }
    private var resolvedTheme: RiffvelioAppearance.Theme { selectedTheme.resolved(systemIsDark: systemAppearance.isDark) }
    @AppStorage(RiffvelioLanguage.defaultsKey) private var language = RiffvelioLanguage.system.rawValue
    var store: Store? { host.store }

    var body: some Scene {
        Window("Riffvelio", id: "main") {
            if let store {
                Shell()
                    .environment(\.locale, (RiffvelioLanguage(rawValue: language) ?? .system).locale)
                    .id(language)
                    .modifier(ReleaseFeedUpdates(store: store))
                    .modifier(RiffvelioUpdateMonitor())
                    .environment(store)
                    .environment(\.riffvelioModalState, modalState)
                    .preferredColorScheme(resolvedTheme.colorScheme)
                    .tint(.greenRI)
                    .onChange(of: selectedTheme) { _, _ in
                        Diagnostics.shared.log(.info, .settingsChanged)
                    }
                    .buttonStyle(RiffvelioButtonStyle())
                    .focusEffectDisabled()
                    .font(.riffvelioBody)
                    .foregroundStyle(Color.riffvelioText)
                    .frame(minWidth: 910, minHeight: 610)
                    .ignoresSafeArea(.container, edges: .top)
                    .background(WindowReader(theme: resolvedTheme) { delegate.mainWindow = $0 })
                    .id(ObjectIdentifier(store))
                    .task(id: ObjectIdentifier(store)) {
                        delegate.store = store
                        await store.start()
                        #if DEBUG
                        if let output = ProcessInfo.processInfo.environment["RIFFVELIO_WINDOW_GOLDENS"] {
                            while delegate.mainWindow == nil {
                                try? await Task.sleep(nanoseconds: 50_000_000)
                            }
                            if let window = delegate.mainWindow {
                                await GoldenWindowCapture.run(store: store, window: window, output: output)
                            }
                        }
                        #endif
                    }
            } else {
                ContentUnavailableView(L("could.not.open.library"), systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text(host.failure)).frame(width: 520, height: 300)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1110, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(L("library.addFolder.menu")) { store?.pickFolder() }.keyboardShortcut("o")
                Button(L("playlist.new.menu")) { store?.dialog = .newPlaylist([]) }.keyboardShortcut("n")
            }
            CommandGroup(replacing: .appSettings) {
                Button(L("settings.menu")) { store?.go(.settings) }.keyboardShortcut(",")
            }
            CommandMenu(L("settings.library.title")) {
                Button(L("navigation.home")) { store?.go(.home) }.keyboardShortcut("1")
                Button(L("all.tracks")) { store?.go(.tracks) }.keyboardShortcut("2")
                Button(L("favorite.tracks")) { store?.go(.favorites) }.keyboardShortcut("3")
                Button(L("history")) { store?.go(.history) }.keyboardShortcut("4")
                Button(L("search")) { store?.focusSearch() }.keyboardShortcut("f")
                Divider()
                Button(L("update.folders")) { store?.scanAll() }.keyboardShortcut("r")
                Button(L("back")) { store?.goBack() }.keyboardShortcut("[")
                Button(L("forward")) { store?.goForward() }.keyboardShortcut("]")
            }
            CommandMenu(L("settings.playback.title")) {
                Button(L("play.pause")) { store?.togglePlayback() }.keyboardShortcut(.space, modifiers: [])
                Button(L("next.track")) { store?.player.next() }.keyboardShortcut(.rightArrow)
                Button(L("previous.track")) { store?.player.previous() }.keyboardShortcut(.leftArrow)
                Button(L("shuffle")) { store?.player.toggleShuffle() }.keyboardShortcut("s")
                Button(L("player.repeat.title")) { store?.player.cycleRepeat() }.keyboardShortcut("r", modifiers: [.command, .shift])
                Button(L("queue.title")) { store?.show(.queue) }.keyboardShortcut("j")
            }
        }
    }
}

struct WindowReader: NSViewRepresentable {
    var theme: RiffvelioAppearance.Theme
    var onWindow: (NSWindow) -> Void

    private static func applyTheme(_ theme: RiffvelioAppearance.Theme, to window: NSWindow) {
        let appearance: NSAppearance?
        switch theme {
        case .system, .dark: appearance = NSAppearance(named: .darkAqua)
        case .light: appearance = NSAppearance(named: .aqua)
        }
        if window.appearance?.name != appearance?.name { window.appearance = appearance }
        window.backgroundColor = theme == .light
            ? NSColor(srgbRed: 231 / 255.0, green: 235 / 255.0, blue: 232 / 255.0, alpha: 1)
            : .black
    }

    final class Reader: NSView {
        var onWindow: ((NSWindow) -> Void)?
        var theme: RiffvelioAppearance.Theme = .dark
        private var mouseMonitor: Any?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let mouseMonitor {
                NSEvent.removeMonitor(mouseMonitor)
                self.mouseMonitor = nil
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            onWindow?(window)
            WindowReader.applyTheme(theme, to: window)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.tabbingMode = .disallowed
            window.isMovableByWindowBackground = false
            // The transparent native title bar also starts drags over SwiftUI controls.
            mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak window] event in
                if let window, event.window === window {
                    window.isMovable = window.frame.height - event.locationInWindow.y > TopBar.barHeight
                }
                return event
            }
        }
    }
    func makeNSView(context: Context) -> NSView {
        let reader = Reader()
        reader.onWindow = onWindow
        reader.theme = theme
        return reader
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        guard let reader = nsView as? Reader, reader.theme != theme else { return }
        reader.theme = theme
        if let window = reader.window { Self.applyTheme(theme, to: window) }
    }
}

struct Shell: View {
    @FocusState private var searching: Bool
    @State private var searchFrame: CGRect = .zero
    @Environment(Store.self) var store
    @State private var backOffset: CGFloat = 0
    @State private var settling = false
    @State private var previewActive = false
    @State private var gestureEntry: UUID?
    var body: some View {
        @Bindable var store = store
        GeometryReader { geo in
            let narrow = geo.size.width < 1020 && store.panel != nil
            let lyricsVisible = store.showingLyrics && store.lyrics != nil
            let side: CGFloat = store.collapsed || narrow ? 72 : store.wide && store.panel == nil ? min(425, geo.size.width * 0.39) : min(312, geo.size.width * 0.315)
            VStack(spacing: 0) {
                TopBar(searching: $searching, searchFrame: $searchFrame).frame(height: TopBar.barHeight)
                HStack(spacing: 8) {
                    Sidebar(compact: side < 100).frame(width: side).pane()
                    MainPage(backOffset: $backOffset, previewActive: $previewActive)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .pane()
                        .overlay(alignment: .bottom) {
                            if let text = store.toast {
                                HStack(spacing: 12) {
                                    Text(text).font(.system(size: 14, weight: .semibold))
                                    if store.toastUndo != nil {
                                        Button { store.undoMessage() } label: {
                                            Image(systemName: "xmark.circle.fill").font(.system(size: 18))
                                        }
                                        .buttonStyle(.plain)
                                        .help(L("undo.removal"))
                                        .accessibilityLabel(L("undo.removal"))
                                    }
                                }
                                .foregroundStyle(.black)
                                .padding(.horizontal, 18).padding(.vertical, 12).background(.white, in: RoundedRectangle(cornerRadius: RiffvelioLayout.panelRadius))
                                .shadow(radius: 18).padding(18)
                            }
                        }
                    if let panel = store.panel {
                        Inspector(panel: panel).frame(width: min(320, geo.size.width * 0.26)).pane()
                    } else {
                        Button { store.show(.nowPlaying) } label: {
                            Image(systemName: "chevron.left").font(.riffvelioLead).foregroundStyle(Color.muted)
                                .frame(width: 32).frame(maxHeight: .infinity).contentShape(Rectangle())
                        }.pane().help(L("player.nowPlaying"))
                    }
                }
                .padding(.leading, 8).padding(.trailing, store.panel == nil ? 0 : 8)
                .environment(\.riffvelioInteractionEnabled, !lyricsVisible)
                .allowsHitTesting(!lyricsVisible)
                .accessibilityHidden(lyricsVisible)
                .overlay {
                    if store.showingLyrics, let lyrics = store.lyrics {
                        LyricsView(lyrics: lyrics, title: store.player.current?.title ?? "")
                            .id(store.currentID)
                    }
                }
                PlaybackBar(player: store.player).frame(height: 88)
            }
            .background(Color.riffvelioCanvas)
            .navigationSwipe(enabled: !store.back.isEmpty && !store.showingLyrics && store.dialog == nil && store.alert == nil && !settling) { distance, ended, cancelled in
                guard !settling else { return }
                if !ended {
                    if !previewActive {
                        gestureEntry = store.navigation.id
                        previewActive = true
                    }
                    backOffset = min(geo.size.width, max(0, distance))
                } else {
                    let commit = !cancelled && InteractiveBackPolicy.shouldCommit(distance: distance, width: geo.size.width)
                    settling = true
                    withAnimation(.easeOut(duration: 0.22), completionCriteria: .logicallyComplete) {
                        backOffset = commit ? geo.size.width : 0
                    } completion: {
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            if commit && gestureEntry == store.navigation.id { store.goBack() }
                            previewActive = false
                            gestureEntry = nil
                            backOffset = 0
                            settling = false
                        }
                    }
                }
            }
        }
        .onChange(of: store.navigation.id) { _, _ in
            if !settling {
                previewActive = false
                backOffset = 0
                gestureEntry = nil
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded { tap in
            if searching && !searchFrame.contains(tap.location) {
                searching = false
            }
        })
        .riffvelioSheet(item: $store.dialog) { dialog in
            DialogView(dialog: dialog).environment(store)
        }
        .alert("Riffvelio", isPresented: Binding(get: { store.alert != nil }, set: { if !$0 { store.alert = nil } })) {
            Button(L("close")) { store.alert = nil }
        } message: { Text(store.alert ?? "") }
    }
}

struct MainPage: View {
    @Binding var backOffset: CGFloat
    @Binding var previewActive: Bool
    @Environment(Store.self) private var store
    @Environment(\.riffvelioInteractionEnabled) private var interactionEnabled
    var body: some View {
        switch store.libraryLaunchState {
        case .loading:
            RiffvelioProgressLabel(L("loading.library"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            Text(L("could.not.load.library"))
                .foregroundStyle(Color.muted)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded:
            page
        }
    }

    private var page: some View { interactivePage }

    private var interactivePage: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let progress = min(1, max(0, backOffset / width))
            ZStack {
                ForEach(displayEntries) { entry in
                    let visible = entry.id == store.navigation.id
                    let revealed = previewActive && entry.id == store.back.last?.id
                    Group {
                        if retainsView(entry.page) {
                            retainedPage(entry)
                        } else {
                            destination(entry.page)
                        }
                    }
                    .environment(\.navigationPreview, visible ? nil : entry)
                    .environment(\.riffvelioInteractionEnabled, interactionEnabled && visible)
                    .allowsHitTesting(visible)
                    .accessibilityHidden(!visible)
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    .background(Color.paneRI)
                    .shadow(color: .black.opacity(visible ? Double(progress) * 0.35 : 0), radius: 12, x: -4)
                    .offset(x: visible ? backOffset : -width * 0.25 * (1 - progress))
                    .opacity(visible || revealed ? 1 : 0)
                    .zIndex(visible ? 2 : revealed ? 1 : 0)
                }
            }
            .clipped()

        }
    }

    private var displayEntries: [NavigationEntry] {
        var entries = retainedEntries
        if let previous = store.back.last, !retainsView(previous.page) {
            entries.append(previous)
        }
        if !retainsView(store.page) { entries.append(store.navigation) }
        return entries
    }

    private func retainsView(_ page: Page) -> Bool {
        page == .home || page == .releaseNews
    }

    private var retainedEntries: [NavigationEntry] {
        (store.back + [store.navigation] + store.forward).filter { retainsView($0.page) }
    }

    @ViewBuilder private func retainedPage(_ entry: NavigationEntry) -> some View {
        if entry.page == .home {
            Discover(entry: entry)
        } else {
            ReleaseNewsView()
        }
    }

    private func destination(_ page: Page) -> some View {
        Group {
            switch page {
            case .home: EmptyView()
            case .releaseNews: ReleaseNewsView()
            case .settings: SettingsPage()
            case .developerSettings: DeveloperSettingsPage()
            case .history, .profile: MusicProfileView()
            case .search: SearchView()
            case .tracks: TracksView()
            case .album(let key): AlbumView(key: key)
            case .playlist(let id): PlaylistView(id: id)
            case .favorites: FavoritesView()
            case .replays: ReplaysView()
            case .artist(let name): ArtistView(name: name)
            case .artists: ArtistsView()
            case .albums: AlbumsView()
            case .playlists: PlaylistsView()
            }
        }
    }
}
