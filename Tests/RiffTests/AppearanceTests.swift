import RiffUI
import XCTest

final class AppearanceTests: XCTestCase {
    func testSystemThemeResolvesImmediatelyToTheCurrentAppearance() {
        XCTAssertEqual(RiffAppearance.Theme.system.resolved(systemIsDark: true), .dark)
        XCTAssertEqual(RiffAppearance.Theme.system.resolved(systemIsDark: false), .light)
        XCTAssertEqual(RiffAppearance.Theme.light.resolved(systemIsDark: true), .light)
        XCTAssertEqual(RiffAppearance.Theme.dark.resolved(systemIsDark: false), .dark)
    }

    func testThemeSelection() {
        XCTAssertEqual(RiffAppearance.selectedTheme(theme: "light"), .light)
        XCTAssertEqual(RiffAppearance.selectedTheme(theme: "dark"), .dark)
        XCTAssertEqual(RiffAppearance.selectedTheme(theme: "system"), .system)
        XCTAssertEqual(RiffAppearance.selectedTheme(theme: "unknown"), .system)
        XCTAssertNil(RiffAppearance.Theme.system.colorScheme)
        XCTAssertEqual(RiffAppearance.Theme.light.colorScheme, .light)
        XCTAssertEqual(RiffAppearance.Theme.dark.colorScheme, .dark)
    }
}
