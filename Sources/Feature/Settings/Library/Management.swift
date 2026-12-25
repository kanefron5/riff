import RiffvelioLocalization
import AppState
import RiffvelioDomain
import RiffvelioUI
import SwiftUI

struct FolderRow: View {
    @Environment(Store.self) var store
    let source: Source
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: source.online ? "externaldrive.fill" : "externaldrive.badge.exclamationmark")
                    .icon(23).foregroundStyle(source.online ? Color.riffvelioAccent : .orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.name).font(.system(size: 17, weight: .bold)).lineLimit(1)
                    Text(source.path).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted).help(source.path)
                }
                Spacer(minLength: 0)
                if store.scans[source.id] != nil {
                    Glyph("stop.circle", L("stop.scanning"), size: 19) { store.cancelScan(source.id) }
                } else {
                    Glyph("arrow.clockwise", L("scan"), size: 18) { store.scan(source.id) }.disabled(!source.online)
                }
                Menu {
                    Button(L("open.in.finder")) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: source.path, isDirectory: true))
                    }.disabled(!source.online)
                    Button(L("remove.from.library"), role: .destructive) { store.dialog = .remove(source) }
                        .disabled(store.scans[source.id] != nil)
                } label: {
                    Image(systemName: "ellipsis").icon(18, weight: .bold)
                }.riffvelioMenu()
            }
            Divider()
            HStack(spacing: 10) {
                Text(trackCount(store.catalog.sourceCounts[source.id] ?? 0)).bold()
                Spacer()
                Toggle(L("auto.update"), isOn: Binding(get: { source.automatic }, set: { store.automatic(source, enabled: $0) })).handCursor()
                    .toggleStyle(.switch).controlSize(.small).fixedSize()
            }
            if !source.online {
                Text(L("folder.unavailable.waiting.for.drive")).foregroundStyle(.orange)
            } else if let n = store.scans[source.id] {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("scanning.files.processed", [String(describing: n)]))
                }.foregroundStyle(Color.muted)
            } else if let date = source.lastScan {
                Text(L("library.updatedAt", [String(describing: date.formatted(date: .abbreviated, time: .shortened))])).foregroundStyle(Color.muted)
            } else { Text(L("scan.incomplete")).foregroundStyle(Color.muted) }
            if let error = store.report[source.id] { Text(error).foregroundStyle(.orange) }
        }.padding(17).background(Color.riffvelioAdaptive(dark: 0x222222, light: 0xf0f3f1), in: RoundedRectangle(cornerRadius: 10))
    }
}
