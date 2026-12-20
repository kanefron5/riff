import AppKit
import RiffUI
import SwiftUI

final class ListCache<Key: Equatable, Value> {
    private var snapshot: (Key, Value)?

    func value(for key: Key, build: () -> Value) -> Value {
        if let snapshot, snapshot.0 == key { return snapshot.1 }
        let value = build()
        snapshot = (key, value)
        return value
    }
}

// AppKit owns scrolling and recycling. SwiftUI keeps the existing row interactions.
struct ReusableTable<Version: Equatable, Row: View>: NSViewRepresentable {
    @Environment(Store.self) private var store
    let version: Version
    let count: Int
    let height: CGFloat
    // Embedded tables share the outer scroll view with headers and footers.
    var embedded = false
    var heights: [CGFloat]? = nil
    var automaticHeight = false
    var initialRow = 0
    var bottomInset: CGFloat = 0
    @ViewBuilder let content: (Int) -> Row

    func makeCoordinator() -> Coordinator {
        heights == nil ? Coordinator() : VariableHeightCoordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let table = NSTableView()
        table.style = .plain
        table.usesAutomaticRowHeights = automaticHeight
        table.headerView = nil
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.focusRingType = .none
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let column = NSTableColumn(identifier: Coordinator.cellID)
        column.minWidth = 0
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.autoresizingMask = [.width]
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        if embedded { return table }
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets.bottom = bottomInset

        scroll.documentView = table
        return scroll
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let table = (view as? NSTableView) ?? ((view as? NSScrollView)?.documentView as? NSTableView) else { return }
        let source = context.coordinator
        let first = source.version == nil
        guard source.version != version || table.rowHeight != height || source.count != count else { return }
        source.version = version
        source.count = count
        source.heights = heights
        source.row = { [store, content] index in
            AnyView(content(index).id(index).environment(store).buttonStyle(RiffButtonStyle())
                .font(.riffBody).foregroundStyle(.white).environment(\.colorScheme, .dark))
        }
        table.rowHeight = height
        table.reloadData()
        // Resolve estimated offsets before the outer scroll view positions mixed-height rows.
        if heights != nil {
            for index in 0..<count { _ = table.rect(ofRow: index) }
        }
        if first && initialRow > 0 && initialRow < count {
            table.scroll(NSPoint(x: 0, y: table.rect(ofRow: initialRow).minY))
        }
    }

    @MainActor class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        static var cellID: NSUserInterfaceItemIdentifier { .init("row") }
        var version: Version?
        var count = 0
        var heights: [CGFloat]?

        var row: ((Int) -> AnyView)?

        func numberOfRows(in tableView: NSTableView) -> Int { count }
        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

        func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row index: Int) -> NSView? {
            guard let view = row?(index) else { return nil }
            if let host = tableView.makeView(withIdentifier: Self.cellID, owner: nil) as? NSHostingView<AnyView> {
                host.rootView = view
                return host
            }
            let host = NSHostingView(rootView: view)
            host.sizingOptions = tableView.usesAutomaticRowHeights ? [.intrinsicContentSize] : []
            host.identifier = Self.cellID
            return host
        }
    }

    // Only mixed lists need AppKit to query each row's height.
    final class VariableHeightCoordinator: Coordinator {
        @objc func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            heights?[row] ?? tableView.rowHeight
        }
    }
}
