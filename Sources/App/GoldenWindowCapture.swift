#if DEBUG
import AppKit
import AppState
import Foundation
import RiffvelioDomain
import RiffvelioUI
import HomeFeature
import NavigationFeature

/// Captures the same native window and Shell used by the app.
@MainActor
enum GoldenWindowCapture {
    static let date = Date(timeIntervalSince1970: 1_767_225_600)

    static func run(store: Store, window: NSWindow, output: String) async {
        do {
            guard store.isDemo, store.libraryLaunchState == .loaded,
                  let track = store.catalog.tracks.first,
                  let playlist = store.catalog.playlists.sorted(by: { $0.id < $1.id }).first?.id else {
                throw NSError(domain: "RiffvelioGoldens", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Демо-медиатека не загружена"])
            }
            if let flag = ProcessInfo.processInfo.environment["RIFFVELIO_GOLDEN_FLAG"],
               !UserDefaults.standard.bool(forKey: flag) {
                throw NSError(domain: "RiffvelioGoldens", code: 3, userInfo: [NSLocalizedDescriptionKey: "Флаг не включён: \(flag)"])
            }
            if let expected = ProcessInfo.processInfo.environment["RIFFVELIO_GOLDEN_THEME"] {
                let defaults = UserDefaults.standard
                let theme = RiffvelioAppearance.selectedTheme(theme: defaults.string(forKey: RiffvelioAppearance.themeKey) ?? "system")
                guard theme.rawValue == expected else {
                    throw NSError(domain: "RiffvelioGoldens", code: 4,
                                  userInfo: [NSLocalizedDescriptionKey: "Тема не совпадает с заданной: \(expected)"])
                }
            }
            store.fixedDisplayDate = date
            prepareDemoScreens(directory: store.directory, now: date)
            window.setContentSize(NSSize(width: 1110, height: 780))
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(nanoseconds: 300_000_000)
            let originalOrigin = window.frame.origin
            window.setFrameOrigin(NSPoint(x: originalOrigin.x + 20, y: originalOrigin.y - 20))
            try await Task.sleep(nanoseconds: 300_000_000)
            try validateWindowControls(window)
            window.setFrameOrigin(originalOrigin)
            let directory = URL(fileURLWithPath: output, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let pages: [(String, Page)] = [
                ("home", .home), ("tracks", .tracks), ("albums", .albums), ("artists", .artists),
                ("playlists", .playlists), ("album", .album(track.albumKey)), ("artist", .artist(track.artist)),
                ("playlist", .playlist(playlist)), ("favorites", .favorites), ("replays", .replays),
                ("history", .history), ("profile", .profile), ("search", .search),
                ("releases", .releaseNews), ("settings", .settings)
            ]
            // The demo files contain silence. Pausing keeps the player and queue visible.
            store.player.play(Array(store.catalog.tracks.prefix(20)), at: 0)
            store.player.pause()
            for (name, page) in pages {
                store.panel = nil
                if store.page == .search { store.query = "" }
                if name == "search" { store.query = "Michael" }
                store.go(page)
                if name == "home" { store.go(.home) }
                try await capture(window: window, directory: directory, name: name)
            }
            store.go(.home)
            store.panel = .queue
            try await capture(window: window, directory: directory, name: "queue")
            store.lyrics = SongLyrics("[00:00.00]Первая строка\n[00:04.00]Вторая строка\n[00:08.00]Третья строка",
                                      source: "LRCLIB", url: "https://lrclib.net")
            store.panel = .nowPlaying
            try await capture(window: window, directory: directory, name: "now-playing")
            store.showingLyrics = true
            try await capture(window: window, directory: directory, name: "lyrics")
            if ProcessInfo.processInfo.environment["RIFFVELIO_README_CAPTURE"] == "1" {
                store.player.seek(5)
                try await capture(window: window, directory: directory, name: "lyrics-later")
            }
            await store.shutdown()
            exit(0)
        } catch {
            FileHandle.standardError.write(Data(("Ошибка снимка окна: " + error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }

    private static func validateWindowControls(_ window: NSWindow) throws {
        if let content = window.contentView, !window.styleMask.contains(.fullScreen) {
            func controls(in view: NSView) -> NSView? {
                if view.identifier?.rawValue == "riffvelio.windowControls" { return view }
                return view.subviews.lazy.compactMap { controls(in: $0) }.first
            }
            guard let controlsView = controls(in: content), controlsView.subviews.count == 3 else {
                throw NSError(domain: "RiffvelioGoldens", code: 4,
                              userInfo: [NSLocalizedDescriptionKey: "Кнопки окна не найдены"])
            }
            let top = content.convert(content.bounds, to: nil).maxY
            for (index, button) in controlsView.subviews.enumerated() {
                let rect = button.convert(button.bounds, to: nil)
                guard !button.isHidden, rect.width > 0, rect.height > 0,
                      abs(rect.midX - (27 + CGFloat(index) * 23)) <= 2,
                      abs(rect.midY - (top - TopBar.barHeight / 2)) <= 2 else {
                    throw NSError(domain: "RiffvelioGoldens", code: 5,
                                  userInfo: [NSLocalizedDescriptionKey: "Кнопка окна смещена: \(rect)"])
                }
            }
        }
    }

    private static func capture(window: NSWindow, directory: URL, name: String) async throws {
        print("Снимок окна: \(name)")
        window.displayIfNeeded()
        try await Task.sleep(nanoseconds: 800_000_000)
        try validateWindowControls(window)
        let path = directory.appendingPathComponent(name + ".png").path
        for _ in 0..<6 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0, FileManager.default.fileExists(atPath: path) { return }
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(nanoseconds: 400_000_000)
        }
        throw NSError(domain: "RiffvelioGoldens", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "Не удалось снять окно. Проверьте разрешение на запись экрана."])
    }
}
#endif
