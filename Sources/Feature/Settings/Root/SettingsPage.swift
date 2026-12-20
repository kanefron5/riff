import AppState
import CrossfadeSettingsFeature
import DeveloperSettingsFeature
import LibrarySettingsFeature
import RecommendationSettingsFeature
import RiffUI
import StorageSettingsFeature
import SwiftUI

package struct SettingsPage: View {
    package init() {}

    @Environment(Store.self) private var store
    @State private var model = SettingsViewModel()
    @FocusState private var focused: Bool

    package var body: some View {
        let sections = model.sections(sources: store.sources)
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Настройки").font(.system(size: 32, weight: .bold))
                        Spacer()
                        Glyph(model.searching ? "xmark" : "magnifyingglass", model.searching ? "Закрыть поиск" : "Поиск по настройкам") {
                            model.toggleSearch()
                        }
                    }
                    if model.searching {
                        SearchField("Поиск по настройкам", text: $model.query)
                            .focused($focused).onAppear { focused = true }
                            .onExitCommand { model.closeSearch() }.padding(.top, 16)
                    }
                    if sections.isEmpty {
                        Text("Настройки не найдены").foregroundStyle(Color.muted).padding(.top, 32)
                    }
                    ForEach(sections, id: \.self) { section in
                        if section != sections.first { Divider() }
                        VStack(alignment: .leading, spacing: 18) {
                            Text(section.rawValue).font(.system(size: 16, weight: .bold))
                            switch section {
                            case .developer: DeveloperSettings()
                            case .library: LibrarySettings()
                            case .playback: CrossfadeSettings(player: store.player)
                            case .recommendations: RecommendationSettings()
                            case .storage: StorageSettings()
                            case .about:
                                LabeledContent("Версия Riff", value: model.version)
                                    .textSelection(.enabled)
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
