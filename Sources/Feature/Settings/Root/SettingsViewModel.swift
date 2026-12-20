import Observation
import RiffDomain

@Observable final class SettingsViewModel {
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
