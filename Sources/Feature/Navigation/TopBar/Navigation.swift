import RiffvelioLocalization
import AppState
import RiffvelioUI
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
                RiffvelioWindowControls().frame(width: 90, height: Self.barHeight).background(dragArea)
                Glyph("chevron.left", L("back"), size: 22, side: 34) { store.goBack() }.disabled(store.back.isEmpty && !store.showingLyrics)
                Glyph("chevron.right", L("forward"), size: 22, side: 34) { store.goForward() }.disabled(store.forward.isEmpty)
                dragArea.frame(minWidth: 4, maxWidth: .infinity)
                Button { store.go(.home); searching = false } label: {
                    Image(systemName: store.page == .home ? "house.fill" : "house")
                        .icon(21, weight: .semibold).foregroundStyle(store.page == .home ? Color.riffvelioText : Color.muted)
                        .frame(width: 48, height: 48)
                }.buttonStyle(HoverButton(base: .raised, radius: 24)).help(L("navigation.home"))
                dragArea.frame(width: 8)
                LibrarySearch(searching: $searching, width: min(475, geo.size.width * 0.428))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { searchFrame = $0 }
                dragArea.frame(minWidth: 4, maxWidth: .infinity)
                HStack(spacing: 0) {
                    dragArea.frame(width: 20)
                    Glyph("gearshape", L("settings.title"),
                          size: 18, active: store.page == .settings) { store.go(.settings) }
                        .overlay(alignment: .topTrailing) {
                            if store.sources.contains(where: { !$0.online }) {
                                Circle().fill(.orange).frame(width: 7, height: 7).padding(2)
                            } else if !store.scans.isEmpty {
                                Circle().fill(Color.greenRI).frame(width: 7, height: 7).padding(2)
                            }
                        }
                    dragArea.frame(width: 8)
                    Button { store.go(store.profileDestination) } label: {
                        Text(store.account.prefix(1).uppercased()).font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 32, height: 32).background(Color(hex: 0xb7d8c6), in: Circle())
                            .frame(width: 48, height: 48).background(Color.raised, in: Circle())
                    }.buttonStyle(.plain).handCursor().help(store.profileDestination.name).accessibilityLabel(store.profileDestination.name)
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
            Image(systemName: "magnifyingglass").icon(21).foregroundStyle(searching ? Color.riffvelioText : Color.muted)
                .allowsHitTesting(false)
            TextField("", text: $store.query)
                .textFieldStyle(.plain).font(.riffvelioLead).focused($searching)
                .accessibilityLabel(L("what.do.you.want.to"))
                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24)
                .overlay(alignment: .leading) {
                    if store.query.isEmpty {
                        Text(L("what.do.you.want.to"))
                            .font(.riffvelioLead)
                            .foregroundStyle(Color.riffvelioAdaptive(dark: 0x999999, light: 0x535e57))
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
                Glyph("xmark", L("clear"), side: 24) { store.query = ""; searching = true }
            }
            Color.muted.opacity(0.65).frame(width: 1, height: 24).allowsHitTesting(false)
            Glyph("tray.full", L("all.tracks"), size: 19, side: 26, active: store.page == .tracks) {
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
            .accessibilityLabel(L("search"))
        }
        .overlay(Capsule().stroke(searching ? Color.riffvelioText : .clear, lineWidth: 2).allowsHitTesting(false))
    }
}
