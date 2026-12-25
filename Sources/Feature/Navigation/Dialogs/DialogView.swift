import RiffvelioLocalization
import AppState
import RiffvelioUI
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
        case .newPlaylist: return L("playlist.new.title")
        case .rename: return L("rename.playlist")
        case .remove: return L("remove.folder.from.library")
        case .delete: return L("playlist.delete.confirm")
        }
    }
    package var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.system(size: 22, weight: .bold))
            switch dialog {
            case .newPlaylist, .rename:
                TextField(L("playlist.name"), text: $name)
                    .textFieldStyle(.roundedBorder).controlSize(.large).focused($focus)
                    .onAppear {
                        if case .rename(let list) = dialog { name = list.name }
                        focus = true
                    }
            case .delete(let list): Text(L("playlist.will.be.deleted.music", [String(describing: list.name)]))
            case .remove(let source):
                Text(L("tracks.from.will.be.removed", [String(describing: source.name)]))
            }
            HStack {
                Spacer()
                Button(L("cancel")) { store.dialog = nil }.keyboardShortcut(.cancelAction).handCursor()
                switch dialog {
                case .newPlaylist, .rename:
                    Button(L("save")) { submit() }.buttonStyle(.borderedProminent).tint(.greenRI).handCursor()
                        .keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                case .delete: Button(L("delete"), role: .destructive) { submit() }.handCursor()
                case .remove: Button(L("remove"), role: .destructive) { submit() }.handCursor()
                }
            }.controlSize(.large).buttonStyle(.bordered)
        }.padding(24).frame(width: 412).background(Color.riffvelioSurface)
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
