import RiffvelioUI
import XCTest

final class AppearanceTests: XCTestCase {
    func testSystemThemeResolvesImmediatelyToTheCurrentAppearance() {
        XCTAssertEqual(RiffvelioAppearance.Theme.system.resolved(systemIsDark: true), .dark)
        XCTAssertEqual(RiffvelioAppearance.Theme.system.resolved(systemIsDark: false), .light)
        XCTAssertEqual(RiffvelioAppearance.Theme.light.resolved(systemIsDark: true), .light)
        XCTAssertEqual(RiffvelioAppearance.Theme.dark.resolved(systemIsDark: false), .dark)
    }

    func testThemeSelection() {
        XCTAssertEqual(RiffvelioAppearance.selectedTheme(theme: "light"), .light)
        XCTAssertEqual(RiffvelioAppearance.selectedTheme(theme: "dark"), .dark)
        XCTAssertEqual(RiffvelioAppearance.selectedTheme(theme: "system"), .system)
        XCTAssertEqual(RiffvelioAppearance.selectedTheme(theme: "unknown"), .system)
        XCTAssertNil(RiffvelioAppearance.Theme.system.colorScheme)
        XCTAssertEqual(RiffvelioAppearance.Theme.light.colorScheme, .light)
        XCTAssertEqual(RiffvelioAppearance.Theme.dark.colorScheme, .dark)
    }
}
