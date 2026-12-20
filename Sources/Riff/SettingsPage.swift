import RiffUI
import SwiftUI

struct SettingsPage: View {
    @Environment(Store.self) private var store
    @State private var searching = false
    @State private var query = ""
    @FocusState private var focused: Bool

    private func closeSearch() {
        query = ""
        searching = false
    }

    var body: some View {
        let sections = SettingsSection.allCases.filter { section in
            return section.matches(query, sources: store.sources)
        }
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Настройки").font(.system(size: 32, weight: .bold))
                        Spacer()
                        Glyph(searching ? "xmark" : "magnifyingglass", searching ? "Закрыть поиск" : "Поиск по настройкам") {
                            if searching { closeSearch() } else { searching = true }
                        }
                    }
                    if searching {
                        SearchField("Поиск по настройкам", text: $query)
                            .focused($focused).onAppear { focused = true }
                            .onExitCommand { closeSearch() }.padding(.top, 16)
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
                            case .storage: StorageSettings(directory: store.directory)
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

private struct CrossfadeSettings: View {
    @ObservedObject var player: Player

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Плавный переход между треками")
                Spacer()
                Text("\(player.crossfade) сек.").monospacedDigit().foregroundStyle(Color.greenRI)
            }
            Text("Изменить время затухания и наложения отрывков.").foregroundStyle(Color.muted)
            HStack(spacing: 12) {
                Text("0 сек.")
                Slider(value: Binding(get: { Double(player.crossfade) },
                                      set: { player.crossfade = Int($0.rounded()) }), in: 0...12).handCursor()
                    .accessibilityLabel("Плавный переход между треками")
                    .accessibilityValue("\(player.crossfade) сек.")
                Text("12 сек.")
            }.foregroundStyle(Color.muted).padding(.top, 6)
        }.font(.riffBody)
    }
}
