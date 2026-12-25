import Foundation
import RiffvelioDomain
import RiffvelioLocalization
import XCTest

final class LocalizationTests: XCTestCase {
    func testTranslationsAndFallback() {
        XCTAssertEqual(localized("settings.title", language: .ru), "Настройки")
        XCTAssertEqual(localized("settings.title", language: .en), "Settings")
        XCTAssertEqual(localized("missing.key", language: .en), "missing.key")
    }

    func testSearchTitleIsSeparateFromSettingsKeywords() {
        XCTAssertEqual(localized("search.library", language: .ru), "Поиск по медиатеке")
        XCTAssertEqual(localized("search.library", language: .en), "Search library")
        XCTAssertTrue(localized("search.library.keywords", language: .ru).contains("автообновление"))
        XCTAssertTrue(localized("search.library.keywords", language: .en).contains("scanning"))
    }

    func testLanguageSelectionAndFormatting() {
        let defaults = UserDefaults.standard
        let key = RiffvelioLanguage.defaultsKey
        let previous = defaults.object(forKey: key)
        defer {
            if let previous { defaults.set(previous, forKey: key) }
            else { defaults.removeObject(forKey: key) }
        }
        defaults.set(RiffvelioLanguage.en.rawValue, forKey: key)
        XCTAssertEqual(trackCount(1), "1 track")
        XCTAssertEqual(trackCount(2), "2 tracks")
        XCTAssertEqual(durationText(125), "2 min.")
        defaults.set(RiffvelioLanguage.ru.rawValue, forKey: key)
        XCTAssertEqual(trackCount(1), "1 трек")
        XCTAssertEqual(trackCount(2), "2 трека")
        XCTAssertEqual(trackCount(11), "11 треков")
        XCTAssertEqual(trackCount(21), "21 трек")
        XCTAssertEqual(MetadataPlaceholder.artist, "Неизвестный исполнитель")
    }
}
