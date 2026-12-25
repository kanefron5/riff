import RiffLocalization
import Foundation
import RiffDomain

enum SettingsSection: String, CaseIterable {
    var title: String {
        switch self {
        case .general: return L("settings.general.title")
        case .library: return L("settings.library.title")
        case .playback: return L("settings.playback.title")
        case .recommendations: return L("settings.recommendations.title")
        case .developer: return L("settings.developer.title")
        case .online: return L("settings.online.title")
        case .storage: return L("settings.storage.title")
        case .about: return L("settings.about.title")
        }
    }

    case general
    case library
    case playback
    case recommendations
    case developer
    case online
    case storage
    case about


    func matches(_ query: String, sources: [Source]) -> Bool {
        let terms: String
        switch self {
        case .general:
            terms = ["search.appearance", "search.language"].flatMap { key in
                [localized(key, language: .ru), localized(key, language: .en)]
            }.joined(separator: " ")
        case .about:
            terms = localized("search.about", language: .ru) + " " + localized("search.about", language: .en)
        case .developer:
            terms = localized("search.developer", language: .ru) + " " + localized("search.developer", language: .en)
        case .online:
            terms = localized("search.online", language: .ru) + " " + localized("search.online", language: .en)
        case .storage:
            terms = localized("search.storage", language: .ru) + " " + localized("search.storage", language: .en)
        case .library:
            terms = localized("search.library.keywords", language: .ru) + " " + localized("search.library.keywords", language: .en) +
                sources.map { $0.name + " " + $0.path }.joined(separator: " ")
        case .playback:
            terms = localized("search.playback", language: .ru) + " " + localized("search.playback", language: .en)
        case .recommendations:
            terms = localized("search.recommendations", language: .ru) + " " + localized("search.recommendations", language: .en)
        }
        let text = title + " " + terms
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains(String($0)) }
    }
}
