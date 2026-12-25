import RiffvelioLocalization
import Foundation
import Observation
import RiffvelioDomain

@Observable final class SettingsViewModel {
    let version: String = {
        let key = "CFBundleShortVersionString"
        if Bundle.main.bundleIdentifier == "dev.zabolotskikh.Riffvelio",
           let version = Bundle.main.object(forInfoDictionaryKey: key) as? String {
            return version
        }
        #if DEBUG
        // swift run запускает бинарник без пакета .app.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../Resources/Info.plist").standardizedFileURL
        if let info = try? NSDictionary(contentsOf: root, error: ()), let version = info[key] as? String {
            return version
        }
        #endif
        return L("common.unavailable")
    }()

    private(set) var searching = false
    var query = ""

    func sections(sources: [Source]) -> [SettingsSection] {
        SettingsSection.allCases.filter { $0.matches(query, sources: sources) }
    }

    func toggleSearch() {
        if searching { closeSearch() } else { searching = true }
    }

    func closeSearch() {
        query = ""
        searching = false
    }
}
