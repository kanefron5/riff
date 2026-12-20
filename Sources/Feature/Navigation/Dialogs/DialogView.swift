import AppState
import RiffUI
import SwiftUI

package struct DialogView: View {
    package init(dialog: Dialog) {
        self.dialog = dialog
    }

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
    package var body: some View {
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
                Button("Отмена") { store.dialog = nil }.keyboardShortcut(.cancelAction).handCursor()
                switch dialog {
                case .newPlaylist, .rename:
                    Button("Сохранить") { submit() }.buttonStyle(.borderedProminent).tint(.greenRI).handCursor()
                        .keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                case .delete: Button("Удалить", role: .destructive) { submit() }.handCursor()
                case .remove: Button("Убрать", role: .destructive) { submit() }.handCursor()
                }
            }.controlSize(.large).buttonStyle(.bordered)
        }.padding(24).frame(width: 412).background(Color.riffSurface)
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
