import Foundation

package enum RiffvelioLanguage: String, CaseIterable {
    case system, ru, en

    package static let defaultsKey = "interface.language"

    package static var selected: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .system
    }

    package var locale: Locale {
        switch self {
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            let language = Locale(identifier: preferred).language.languageCode?.identifier
            return Locale(identifier: language == "ru" ? "ru" : "en")
        case .ru: return Locale(identifier: "ru")
        case .en: return Locale(identifier: "en")
        }
    }

    package var title: String {
        switch self {
        case .system: return L("settings.language.system")
        case .ru: return L("settings.language.russian")
        case .en: return L("language.english")
        }
    }
}

private enum LocalizationResources {
    static let bundles: [String: Bundle] = {
        var result = [String: Bundle]()
        for language in ["ru", "en"] {
            if let path = Bundle.module.path(forResource: language, ofType: "lproj"),
               let bundle = Bundle(path: path) {
                result[language] = bundle
            }
        }
        return result
    }()
}

package func localized(_ key: String, language: RiffvelioLanguage = .selected) -> String {
    let code = language.locale.identifier
    return LocalizationResources.bundles[code]?.localizedString(forKey: key, value: key, table: nil) ?? key
}

package enum MetadataPlaceholder {
    private static let artistKey = "unknown.artist"
    private static let albumKey = "unknown.album"

    // Existing libraries store these values in Russian. Keep their identity stable.
    package static var artist: String { localized(artistKey, language: .ru) }
    package static var album: String { localized(albumKey, language: .ru) }

    package static func display(_ value: String) -> String {
        if value == artist { return localized(artistKey) }
        if value == album { return localized(albumKey) }
        return value
    }
}

package func L(_ key: String, _ arguments: [String] = []) -> String {
    let format = localized(key)
    guard !arguments.isEmpty else { return format }
    let parts = format.components(separatedBy: "%@")
    guard parts.count == arguments.count + 1 else { return format }
    return zip(parts, arguments).map { $0 + $1 }.joined() + (parts.last ?? "")
}
