import AppState
import RiffDomain
import RiffUI
import SwiftUI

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
                }.riffMenu()
            }
            Divider()
            HStack(spacing: 10) {
                Text(trackCount(store.catalog.sourceCounts[source.id] ?? 0)).bold()
                Spacer()
                Toggle("Автообновление", isOn: Binding(get: { source.automatic }, set: { store.automatic(source, enabled: $0) })).handCursor()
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
