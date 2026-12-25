import Foundation
import XCTest

final class WindowGoldenTests: XCTestCase {
    func testApplicationWindows() throws {
        guard let path = ProcessInfo.processInfo.environment["RIFFVELIO_WINDOW_ACTUAL"] else {
            throw XCTSkip("Запустите Tools/window_goldens.py для проверки окна Riffvelio")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let allNames = ["home", "tracks", "albums", "artists", "playlists", "album", "artist", "playlist",
                     "favorites", "replays", "history", "profile", "search", "releases", "settings",
                     "queue", "now-playing", "lyrics"]
        let selected = ProcessInfo.processInfo.environment["RIFFVELIO_GOLDEN_FRAMES"]?.split(separator: ",").map(String.init)
        let names = selected ?? allNames
        XCTAssertTrue(names.allSatisfy { allNames.contains($0) })
        for name in names {
            let png = try Data(contentsOf: directory.appendingPathComponent(name + ".png"))
            let normalized = try GoldenComparison.resized(png, width: 1110, height: 780)
            try GoldenComparison.check(normalized, name: name + ".png")
        }
    }
}
