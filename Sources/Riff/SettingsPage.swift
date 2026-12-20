import SwiftUI

enum SettingsSection: String, CaseIterable {
    case library = "Медиатека"
    case playback = "Воспроизведение"
    case recommendations = "Рекомендации"
    case developer = "Для разработчиков"
    case storage = "Хранилище"

    func matches(_ query: String, sources: [Source]) -> Bool {
        let terms: String
        switch self {
        case .developer:
            terms = "debug отладка история изменения весов в рекомендациях журнал"
        case .storage:
            terms = "служебные файлы место на диске размер база медиатеки рекомендации кэш кеш обложек папка Finder"
        case .library:
            terms = "исполнители исполнителей альбомов группировка теги album artist приглашённые фиты папки с музыкой добавить диск обновить сканирование автообновление все треки " +
                sources.map { $0.name + " " + $0.path }.joined(separator: " ")
        case .playback:
            terms = "плавный переход между треками затухание затухания наложение наложения кроссфейд crossfade"
        case .recommendations:
            terms = "локальные рекомендации моя волна радио музыка без остановки автопродолжение очередь воспроизведение анализ музыки индекс индексация перестроить сбросить пауза продолжить Discogs-EffNet"
        }
        let text = rawValue + " " + terms
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains(String($0)) }
    }
}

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
                        TextField("Поиск по настройкам", text: $query)
                            .textFieldStyle(.plain).padding(10)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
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

private struct SettingRow<Control: View>: View {
    let title: String
    let detail: String
    var help: String? = nil
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(title)
                    if let help {
                        Image(systemName: "questionmark.circle").foregroundStyle(Color.muted)
                            .accessibilityLabel(help).help(help)
                    }
                }
                Text(detail).foregroundStyle(Color.muted).lineSpacing(2)
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            control().fixedSize().labelsHidden()
        }.font(.system(size: 14))
    }
}

private struct SettingsButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 14, weight: .bold))
            .padding(.horizontal, 16).frame(height: 34)
            .background(.white.opacity(configuration.isPressed ? 0.18 : 0.1), in: Capsule())
            .pointerStyle(enabled ? .link : nil)
            .opacity(enabled ? 1 : 0.45)
    }
}

private struct LibrarySettings: View {
    @Environment(Store.self) private var store
    var body: some View {
        @Bindable var settings = store
        SettingRow(title: "Только исполнители альбомов",
                   detail: "В разделе «Исполнители» показывать имена из тега Album Artist. Если тег пуст, использовать первого исполнителя трека. Приглашённых артистов по-прежнему можно найти по трекам.") {
            Toggle("Только исполнители альбомов", isOn: $settings.albumArtistsOnly).handCursor()
        }
        SettingRow(title: "Папки с музыкой", detail: "Riff ищет треки и во вложенных папках. При отключении диска список треков сохранится.") {
            Button("Добавить папку") { store.pickFolder() }.buttonStyle(SettingsButton())
        }
        if !store.sources.isEmpty {
            SettingRow(title: "Обновление медиатеки", detail: "При автообновлении Riff проверяет папки при запуске и каждые 10 минут.") {
                Button("Обновить все") { store.scanAll() }.buttonStyle(SettingsButton())
                    .disabled(store.sources.allSatisfy { !$0.online || store.scans[$0.id] != nil })
            }
            ForEach(store.sources) { source in FolderRow(source: source) }
            if !store.catalog.tracks.isEmpty {
                Button { store.go(.tracks) } label: {
                    HStack { Text("Все треки").bold(); Image(systemName: "chevron.right") }
                }
            }
        }
    }
}

private struct StorageSettings: View {
    let directory: URL
    @State private var usage: StorageUsage?
    @State private var loading = true
    @State private var revision = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Занято на диске")
                Text(usage.map { StorageUsage.formatted($0.total) } ??
                     (loading ? "Подсчёт…" : "Размер недоступен")).foregroundStyle(Color.muted)
                Spacer()
                Glyph("arrow.clockwise", "Обновить размер") { revision += 1 }.disabled(loading)
            }
            if let usage {
                SettingRow(title: "База медиатеки", detail: "Треки, плейлисты, история и индекс рекомендаций.") {
                    Text(StorageUsage.formatted(usage.database)).monospacedDigit()
                }
                HStack {
                    Text("Кеш обложек")
                    Spacer()
                    Text(StorageUsage.formatted(usage.artwork)).monospacedDigit()
                }
            }
            SettingRow(title: "Папка хранилища", detail: directory.path) {
                Button("Открыть в Finder") { NSWorkspace.shared.open(directory) }.buttonStyle(SettingsButton())
            }
        }
        .font(.system(size: 14))
        .task(id: revision, priority: .utility) {
            loading = true
            let worker = Task.detached(priority: .utility) { [directory] in
                try StorageUsage.measure(in: directory)
            }
            let result = await withTaskCancellationHandler {
                try? await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            usage = result
            loading = false
        }
    }
}

private struct RecommendationSettings: View {
    @Environment(Store.self) private var store

    private var explanation: String {
        let intro = "Для «Моей волны» и радио Riff сравнивает звучание треков по нескольким фрагментам каждой записи. Всё происходит на этом Mac."
        let count = store.catalog.tracks.count
        guard !store.recommendations else { return intro }
        let time = count > 0 ? " В вашей медиатеке \(trackCount(count)). На полный анализ потребуется \(AudioProgress.estimate(tracks: count))." : ""
        return intro + "\n\nПервый анализ может занять много времени." + time + " Музыку можно слушать сразу. После перезапуска анализ продолжится."
    }

    var body: some View {
        @Bindable var settings = store
        SettingRow(title: "Локальные рекомендации", detail: explanation) {
            Toggle("Локальные рекомендации", isOn: $settings.recommendations).handCursor()
        }
        if store.recommendations { IndexSettings() }
        SettingRow(title: "Музыка без остановки",
                   detail: store.recommendations ? "Подбирать похожие треки, когда очередь закончится." : "Сначала включите локальные рекомендации.",
                   help: "Когда закончится альбом, плейлист или очередь, Riff продолжит играть музыку из вашей медиатеки. Он подберёт треки по тому, что вы только что слушали и что вам нравится. Если включён повтор, сначала выключите его. «Моя волна» и радио по треку работают независимо от этой настройки.") {
            Toggle("Музыка без остановки", isOn: $settings.continuation).handCursor().disabled(!store.recommendations)
        }
    }
}

private struct IndexSettings: View {
    @Environment(Store.self) private var store
    @State private var rebuild = false
    @State private var confirming = false
    var body: some View {
        let state = store.progress
        VStack(alignment: .leading, spacing: 12) {
            SettingRow(title: "Анализ треков для рекомендаций", detail: "Обработано треков: \(state.indexed) из \(state.total)") {
                if store.paused || state.running {
                    Button(store.paused ? "Продолжить" : "Пауза") { store.paused.toggle() }.buttonStyle(SettingsButton())
                }
            }
            if store.paused {
                Text("Анализ приостановлен").foregroundStyle(Color.muted)
            } else if state.running && state.remaining > 0 {
                let time = AudioProgress.estimate(tracks: state.remaining, secondsPerTrack: state.secondsPerTrack)
                Text("До завершения \(time). Можно продолжать слушать музыку.")
                    .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            ProgressView(value: Double(state.indexed), total: Double(max(1,state.total)))
            if state.offline > 0 { Text("Нет доступа к трекам: \(state.offline)") }
            if let error = state.error {
                Text("Ошибок: \(state.failed) · \(error)").foregroundStyle(.orange).lineLimit(3)
            }
            HStack {
                Button("Перестроить") { rebuild = true; confirming = true }
                Button("Сбросить") { rebuild = false; confirming = true }
            }.buttonStyle(SettingsButton())
            Text("Discogs-EffNet · Pablo Alonso, MTG-UPF · CC BY-NC-SA 4.0")
                .font(.caption).foregroundStyle(Color.muted)
        }.disabled(store.resetting)
        .alert("Удалить индекс рекомендаций?", isPresented: $confirming) {
            Button("Отмена", role: .cancel) {}.handCursor()
            Button(rebuild ? "Перестроить" : "Сбросить", role: .destructive) {
                store.resetAudio(rebuild: rebuild)
            }
        } message: {
            Text(rebuild ? "Анализ начнётся заново. История сохранится." : "Анализ встанет на паузу. История сохранится.")
        }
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
        }.font(.system(size: 14))
    }
}

private struct DeveloperSettings: View {
    @Environment(Store.self) private var store
    @State private var showing = false

    var body: some View {
        @Bindable var log = store.weightLog
        SettingRow(title: "История весов рекомендаций",
                   detail: "Хранить последние 1 000 изменений в памяти до выхода из Riff или отключения записи.") {
            HStack {
                Button("Открыть журнал") { showing = true }
                    .buttonStyle(SettingsButton()).disabled(!log.enabled)
                Toggle("Запись", isOn: $log.enabled).labelsHidden()
                    .onChange(of: log.enabled) {
                        if log.enabled { log.update(store.catalog, store.listens) }
                    }
            }
        }
        .sheet(isPresented: $showing) { WeightPanel() }
    }
}

private struct WeightPanel: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    @State private var current = false

    var body: some View {
        let entries = current ? WeightLog.contributions(store.catalog, store.listens) : store.weightLog.changes
        let rows = entries.filter {
            query.isEmpty || $0.title.localizedStandardContains(query) || $0.reason.localizedStandardContains(query)
        }
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("История весов").font(.title.bold())
                Spacer()
                Glyph("xmark", "Закрыть") { dismiss() }
            }
            Picker("Режим", selection: $current) {
                Text("Изменения за сеанс").tag(false)
                Text("Текущие веса").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            Text(current
                 ? "Вклад каждого события в текущий вес трека. Учитываются избранное, плейлисты и последние 5 000 прослушиваний. Для плейлистов дата добавления неизвестна."
                 : "Изменение и вес трека после действия. Влияние прослушиваний со временем снижается. Это снижение отдельно не записывается.")
                .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            TextField("Трек, исполнитель или причина", text: $query)
                .textFieldStyle(.plain).padding(10)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Text("Время").frame(width: 76, alignment: .leading)
                Text("Трек и причина")
                Spacer()
                Text(current ? "Вклад" : "Изменение").frame(width: 90, alignment: .trailing)
                Text("Вес").frame(width: 80, alignment: .trailing)
            }.font(.caption).foregroundStyle(Color.muted)
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(rows) { row in
                        Divider()
                        HStack {
                            if let date = row.date {
                                Text(date.formatted(date: current ? .numeric : .omitted, time: current ? .omitted : .standard)).font(.caption).frame(width: 76, alignment: .leading)
                                    .help(date.formatted(date: .numeric, time: .standard))
                            } else {
                                Text("-").frame(width: 76, alignment: .leading)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.title).lineLimit(1).help(row.title)
                                Text(row.reason).foregroundStyle(Color.muted).font(.callout)
                            }
                            Spacer()
                            Text(String(format: "%+.3f", row.delta))
                                .foregroundStyle(row.delta > 0 ? Color.greenRI : Color.orange)
                                .frame(width: 90, alignment: .trailing)
                            Text(String(format: "%.3f", row.total)).frame(width: 80, alignment: .trailing)
                        }.monospacedDigit()
                    }
                }
            }.overlay {
                if rows.isEmpty {
                    Text(query.isEmpty ? "Пока нет изменений. Включите трек или добавьте его в избранное." : "Ничего не найдено")
                        .foregroundStyle(Color.muted)
                }
            }
        }
        .padding(24).frame(width: 720, height: 520).background(Color.paneRI)
        .onExitCommand { dismiss() }
    }
}
