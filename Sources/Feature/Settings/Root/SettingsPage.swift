import SettingsUI
import RiffLocalization
import RiffLocalization
import AppState
import CrossfadeSettingsFeature
import DeveloperSettingsFeature
import LibrarySettingsFeature
import RecommendationSettingsFeature
import RiffUI
import RiffDomain
import StorageSettingsFeature
import SwiftUI

package struct SettingsPage: View {
    package init() {}

    @Environment(Store.self) private var store
    @Environment(\.navigationPreview) private var preview
    private var currentEntry: NavigationEntry { preview ?? store.navigation }
    @State private var model = SettingsViewModel()
    @FocusState private var focused: Bool

    package var body: some View {
        let entry = currentEntry
        let sections = SettingsSection.allCases.filter { $0.matches(entry.settingsQuery, sources: store.sources) }
        GeometryReader { geo in
            NavigationScrollView(saved: { [entry = currentEntry] in entry.scroll.offset }, save: { [entry = currentEntry] in entry.scroll.offset = $0 }) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(L("settings.title")).font(.system(size: 32, weight: .bold))
                        Spacer()
                        Glyph(entry.settingsSearching ? "xmark" : "magnifyingglass", entry.settingsSearching ? L("close.search") : L("search.settings")) {
                            entry.settingsSearching.toggle()
                            if !entry.settingsSearching { entry.settingsQuery = "" }
                        }
                    }
                    if entry.settingsSearching {
                        SearchField(L("search.settings"), text: Bindable(entry).settingsQuery)
                            .focused($focused).onAppear { focused = true }
                            .onExitCommand { entry.settingsQuery = ""; entry.settingsSearching = false }.padding(.top, 16)
                    }
                    if sections.isEmpty {
                        Text(L("settings.search.empty")).foregroundStyle(Color.muted).padding(.top, 32)
                    }
                    ForEach(sections, id: \.self) { section in
                        if section != sections.first { Divider() }
                        VStack(alignment: .leading, spacing: 18) {
                            HStack(spacing: 6) {
                                if section == .online { CloudIndicator() }
                                Text(section.title).font(.system(size: 16, weight: .bold))
                            }
                            switch section {
                            case .general:
                                AppearanceSettings()
                                LanguageSettings()
                            case .developer: DeveloperSettings()
                            case .online: OnlineSettings()
                            case .library: LibrarySettings()
                            case .playback: CrossfadeSettings(player: store.player)
                            case .recommendations: RecommendationSettings()
                            case .storage: StorageSettings()
                            case .about:
                                AboutSettings(version: model.version)
                            }
                        }.padding(.vertical, section == sections.first ? 36 : 28)
                    }
                }
                .frame(maxWidth: 820, alignment: .leading)
                .padding(.horizontal, geo.size.width < 500 ? 18 : 32).padding(.vertical, 30)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color.paneRI).toggleStyle(.switch).tint(Color.greenRI)
    }
}

private struct OnlineSettings: View {
    @Environment(Store.self) private var store
    @AppStorage(UpdatePreferences.automatic) private var automaticUpdates = false

    var body: some View {
        @Bindable var settings = store
        Text(L("settings.online.description"))
            .foregroundStyle(Color.muted)
        SettingRow(title: L("update.automatic.title"), detail: L("update.automatic.detail")) {
            Toggle(L("update.automatic.title"), isOn: $automaticUpdates).handCursor()
        }
        SettingRow(title: L("lyrics.online.search"), detail: L("lyrics.online.search.detail")) {
            Toggle(L("lyrics.online.search"), isOn: $settings.onlineLyricSearch).handCursor()
        }
        SettingRow(title: L("lyrics.online.fetch"), detail: L("lyrics.online.fetch.detail")) {
            Toggle(L("lyrics.online.fetch"), isOn: $settings.onlineLyricsEnabled).handCursor()
        }
        SettingRow(title: L("releases.online.title"), detail: L("releases.online.detail")) {
            Toggle(L("releases.online.title"), isOn: $settings.releaseDiscoveryEnabled).handCursor()
        }
        if store.releaseDiscoveryEnabled {
            SettingRow(title: L("new.release.search.depth"), detail: L("how.far.back.to.search")) {
                FilterMenu(ReleaseSearchDepth.choices.map { ($0, ReleaseSearchDepth.title($0)) },
                           selection: $settings.releaseSearchYears, symbol: "calendar")
            }
        }
    }
}


private struct LanguageSettings: View {
    @AppStorage(RiffLanguage.defaultsKey) private var language = RiffLanguage.system.rawValue

    var body: some View {
        SettingRow(title: L("settings.language.title"), detail: L("settings.language.description")) {
            FilterMenu(RiffLanguage.allCases.map { ($0.rawValue, $0.title) },
                       selection: $language, symbol: "globe")
        }
    }
}

private struct AppearanceSettings: View {
    @AppStorage(RiffAppearance.themeKey) private var theme = RiffAppearance.Theme.system.rawValue

    private func title(_ value: RiffAppearance.Theme) -> String {
        switch value {
        case .system: return L("appearance.system")
        case .dark: return L("appearance.dark")
        case .light: return L("appearance.light")
        }
    }

    var body: some View {
        SettingRow(title: L("appearance.theme"), detail: L("appearance.detail")) {
            FilterMenu(RiffAppearance.Theme.allCases.map { ($0.rawValue, title($0)) },
                       selection: $theme, symbol: "circle.lefthalf.filled")
        }
    }
}
