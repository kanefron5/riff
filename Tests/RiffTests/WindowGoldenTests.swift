import Foundation
import XCTest

final class WindowGoldenTests: XCTestCase {
    func testApplicationWindows() throws {
        guard let path = ProcessInfo.processInfo.environment["RIFF_WINDOW_ACTUAL"] else {
            throw XCTSkip("Запустите Tools/window_goldens.py для проверки окна Riff")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let names = ["home", "tracks", "albums", "artists", "playlists", "album", "artist", "playlist",
                     "favorites", "replays", "history", "profile", "search", "releases", "settings",
                     "queue", "now-playing", "lyrics"]
        for name in names {
            let png = try Data(contentsOf: directory.appendingPathComponent(name + ".png"))
            let normalized = try GoldenComparison.resized(png, width: 1110, height: 780)
            try GoldenComparison.check(normalized, name: name + ".png")
        }
    }
}
