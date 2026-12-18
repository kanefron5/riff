import SwiftUI

struct SourcesView: View {
    @Environment(Store.self) var store
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Папки с музыкой").font(.system(size: 32, weight: .heavy))
                Text("Riff ищет музыку во вложенных папках. Если отключить диск, треки и обложки останутся в медиатеке.")
                    .foregroundStyle(Color.muted).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    GreenButton(title: "Добавить папку", icon: "plus") { store.pickFolder() }
                    if !store.sources.isEmpty {
                        Button { store.scanAll() } label: { Label("Обновить все", systemImage: "arrow.clockwise").bold() }
                            .disabled(store.sources.allSatisfy { !$0.online || store.scans[$0.id] != nil })
                    }
                }.padding(.bottom, 6)
                ForEach(store.sources) { source in FolderRow(source: source) }
                if store.sources.isEmpty {
                    Vinyl().frame(width: 212, height: 156).frame(maxWidth: .infinity).padding(.top, 22)
                } else if !store.catalog.tracks.isEmpty {
                    Button { store.go(.tracks) } label: {
                        HStack { Text("Все треки").bold(); Image(systemName: "chevron.right") }
                    }.padding(.top, 6)
                }
                Text("При автообновлении Riff проверяет папку при запуске и каждые 10 минут, пока приложение открыто. Файлы остаются на диске.")
                    .foregroundStyle(Color.muted).font(.system(size: 13)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            }.padding(28).frame(maxWidth: .infinity, alignment: .leading)
        }.background(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0x233d34), .paneRI], startPoint: .top, endPoint: .bottom).frame(height: 215)
        }
    }
}

struct FolderRow: View {
    @Environment(Store.self) var store
    let source: Source
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: source.online ? "externaldrive.fill" : "externaldrive.badge.exclamationmark")
                    .icon(23).foregroundStyle(source.online ? Color.greenRI : .orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.name).font(.system(size: 17, weight: .bold)).lineLimit(1)
                    Text(source.path).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted).help(source.path)
                }
                Spacer(minLength: 0)
                if store.scans[source.id] != nil {
                    Glyph("stop.circle", "Остановить сканирование", size: 19) { store.cancelScan(source.id) }
                } else {
                    Glyph("arrow.clockwise", "Сканировать", size: 18) { store.scan(source.id) }.disabled(!source.online)
                }
                Menu {
                    Button("Открыть в Finder") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: source.path, isDirectory: true))
                    }.disabled(!source.online)
                    Button("Убрать из медиатеки…", role: .destructive) { store.dialog = .remove(source) }
                        .disabled(store.scans[source.id] != nil)
                } label: {
                    Image(systemName: "ellipsis").icon(18, weight: .bold)
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
            Divider()
            HStack(spacing: 10) {
                Text(trackCount(store.catalog.sourceCounts[source.id] ?? 0)).bold()
                Spacer()
                Toggle("Автообновление", isOn: Binding(get: { source.automatic }, set: { store.automatic(source, enabled: $0) }))
                    .toggleStyle(.switch).controlSize(.small).fixedSize()
            }
            if !source.online {
                Text("Папка недоступна. Ждём подключения диска.").foregroundStyle(.orange)
            } else if let n = store.scans[source.id] {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Сканирование • обработано файлов \(n)")
                }.foregroundStyle(Color.muted)
            } else if let date = source.lastScan {
                Text("Обновлено \(date.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(Color.muted)
            } else { Text("Сканирование не завершено").foregroundStyle(Color.muted) }
            if let error = store.report[source.id] { Text(error).foregroundStyle(.orange) }
        }.padding(17).background(Color(hex: 0x222222), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct DialogView: View {
    @Environment(Store.self) var store
    let dialog: Dialog
    @State private var name = ""
    @FocusState private var focus: Bool

    var title: String {
        switch dialog {
        case .newPlaylist: return "Новый плейлист"
        case .rename: return "Переименовать плейлист"
        case .remove: return "Убрать папку из медиатеки?"
        case .delete: return "Удалить плейлист?"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.system(size: 22, weight: .bold))
            switch dialog {
            case .newPlaylist, .rename:
                TextField("Название плейлиста", text: $name)
                    .textFieldStyle(.roundedBorder).controlSize(.large).focused($focus)
                    .onAppear {
                        if case .rename(let list) = dialog { name = list.name }
                        focus = true
                    }
            case .delete(let list): Text("Плейлист «\(list.name)» будет удалён. Музыка останется в медиатеке.")
            case .remove(let source):
                Text("Треки из «\(source.name)» исчезнут из медиатеки до повторного добавления папки. Файлы на диске останутся на месте.")
            }
            HStack {
                Spacer()
                Button("Отмена") { store.dialog = nil }.keyboardShortcut(.cancelAction)
                switch dialog {
                case .newPlaylist, .rename:
                    Button("Сохранить") { submit() }.buttonStyle(.borderedProminent).tint(.greenRI)
                        .keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                case .delete: Button("Удалить", role: .destructive) { submit() }
                case .remove: Button("Убрать", role: .destructive) { submit() }
                }
            }.controlSize(.large).buttonStyle(.bordered)
        }.padding(24).frame(width: 412).background(Color(hex: 0x242424))
    }
    func submit() {
        store.dialog = nil
        switch dialog {
        case .newPlaylist(let id): store.create(name, with: id)
        case .rename(let list): store.rename(list, to: name)
        case .delete(let list): store.delete(list)
        case .remove(let source): store.remove(source)
        }
    }
}
