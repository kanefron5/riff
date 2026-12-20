import AppState
import RiffUI
import SwiftUI

struct WindowDragArea: NSViewRepresentable {
    final class Region: NSView {
        override func mouseDown(with event: NSEvent) {
            window?.isMovable = true
            window?.performDrag(with: event)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Region, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func makeNSView(context: Context) -> Region { Region() }
    func updateNSView(_ view: Region, context: Context) {}
}

package struct TopBar: View {
    package init(searching: FocusState<Bool>.Binding, searchFrame: Binding<CGRect>) {
        self._searching = searching
        self._searchFrame = searchFrame
    }

    package static let barHeight: CGFloat = 64
    @Environment(Store.self) var store
    @FocusState.Binding var searching: Bool
    @Binding var searchFrame: CGRect
    private var dragArea: some View {
        WindowDragArea()
    }

    package var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                dragArea.frame(width: 90)
                Glyph("chevron.left", "Назад", size: 22, side: 34) { store.goBack() }.disabled(store.back.isEmpty && !store.showingLyrics)
                Glyph("chevron.right", "Вперёд", size: 22, side: 34) { store.goForward() }.disabled(store.forward.isEmpty)
                dragArea.frame(minWidth: 4, maxWidth: .infinity)
                Button { store.go(.home); searching = false } label: {
                    Image(systemName: store.page == .home ? "house.fill" : "house")
                        .icon(21, weight: .semibold).foregroundStyle(store.page == .home ? .white : Color.muted)
                        .frame(width: 48, height: 48)
                }.buttonStyle(HoverButton(base: .raised, radius: 24)).help("Главная")
                dragArea.frame(width: 8)
                LibrarySearch(searching: $searching, width: min(475, geo.size.width * 0.428))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { searchFrame = $0 }
                dragArea.frame(minWidth: 4, maxWidth: .infinity)
                HStack(spacing: 0) {
                    dragArea.frame(width: 20)
                    Glyph("chart.bar.xaxis", "История и статистика", size: 17, active: store.page == .history) { store.go(.history) }
                    dragArea.frame(width: 8)
                    Glyph("gearshape", "Настройки",
                          size: 18, active: store.page == .settings) { store.go(.settings) }
                        .overlay(alignment: .topTrailing) {
                            if store.sources.contains(where: { !$0.online }) {
                                Circle().fill(.orange).frame(width: 7, height: 7).padding(2)
                            } else if !store.scans.isEmpty {
                                Circle().fill(Color.greenRI).frame(width: 7, height: 7).padding(2)
                            }
                        }
                    dragArea.frame(width: 8)
                    Menu {
                        Button("Настройки") { store.go(.settings) }
                        Button("Добавить папку…") { store.pickFolder() }
                        Button("Обновить все папки") { store.scanAll() }.disabled(store.sources.allSatisfy { !$0.online })
                        Divider()
                        Button("Статистика прослушивания") { store.go(.history) }
                        Button("На повторе") { store.go(.replays) }
                    } label: {
                        Text(store.account.prefix(1).uppercased()).font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 32, height: 32).background(Color(hex: 0xb7d8c6), in: Circle())
                            .frame(width: 48, height: 48).background(Color.raised, in: Circle())
                    }.riffMenu().help(store.account)
                    dragArea.frame(width: 8)
                }
            }
            .frame(width: geo.size.width, height: Self.barHeight)
            .overlay(alignment: .top) { dragArea.frame(height: 8) }
            .overlay(alignment: .bottom) { dragArea.frame(height: 8) }
        }
        .onChange(of: searching) { _, value in if value && !store.query.isEmpty { store.go(.search) } }
        .onChange(of: store.searchFocus) { _, _ in searching = true; store.go(.search) }
        .onChange(of: store.page) { _, page in if page != .search { searching = false } }
    }
}

private struct LibrarySearch: View {
    @Environment(Store.self) private var store
    @FocusState.Binding var searching: Bool
    let width: CGFloat

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").icon(21).foregroundStyle(searching ? .white : Color.muted)
                .allowsHitTesting(false)
            TextField("", text: $store.query)
                .textFieldStyle(.plain).font(.riffLead).focused($searching)
                .accessibilityLabel("Что хочешь включить?")
                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24)
                .overlay(alignment: .leading) {
                    if store.query.isEmpty {
                        Text("Что хочешь включить?")
                            .font(.riffLead)
                            .foregroundStyle(Color(hex: 0x999999))
                            .lineLimit(1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .onChange(of: store.query) { _, value in
                    if !value.isEmpty { store.go(.search) }
                }
                .onSubmit { store.go(.search); searching = false }
                .onExitCommand { store.query = ""; searching = false; if store.page == .search { store.goBack() } }
            if !store.query.isEmpty {
                Glyph("xmark", "Очистить", side: 24) { store.query = ""; searching = true }
            }
            Color.muted.opacity(0.65).frame(width: 1, height: 24).allowsHitTesting(false)
            Glyph("tray.full", "Все треки", size: 19, side: 26, active: store.page == .tracks) {
                searching = false; store.go(.tracks)
            }
        }
        .padding(.leading, 13).padding(.trailing, 14)
        .frame(width: width, height: 48)
        .background {
            Button { searching = true } label: {
                Capsule().fill(Color.raised).contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .handCursor()
            .accessibilityLabel("Поиск")
        }
        .overlay(Capsule().stroke(searching ? Color.white : .clear, lineWidth: 2).allowsHitTesting(false))
    }
}
