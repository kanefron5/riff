import AppKit
import AppState
import RiffvelioUI
import SwiftUI

package struct TableRowUpdate: Equatable {
    let index: Int
    let revision: UUID
    package init(index: Int, revision: UUID) {
        self.index = index
        self.revision = revision
    }
}

// AppKit owns scrolling and recycling. SwiftUI keeps the existing row interactions.
package struct ReusableTable<Version: Equatable, Row: View>: NSViewRepresentable {
    package init(version: Version,
                 count: Int,
                 height: CGFloat,
                 embedded: Bool = false,
                 heights: [CGFloat]? = nil,
                 rowUpdate: TableRowUpdate? = nil,
                 automaticHeight: Bool = false,
                 initialRow: Int = 0,
                 bottomInset: CGFloat = 0,
                 reorder: TableReorder? = nil,
                 @ViewBuilder content: @escaping (Int) -> Row) {
        self.version = version
        self.count = count
        self.height = height
        self.embedded = embedded
        self.heights = heights
        self.rowUpdate = rowUpdate
        self.automaticHeight = automaticHeight
        self.initialRow = initialRow
        self.bottomInset = bottomInset
        self.reorder = reorder
        self.content = content
    }

    @Environment(Store.self) private var store
    @Environment(\.riffvelioInteractionEnabled) private var interactionEnabled
    @Environment(\.navigationPreview) private var preview
    let version: Version
    let count: Int
    let height: CGFloat
    // Embedded tables share the outer scroll view with headers and footers.
    var embedded = false
    var heights: [CGFloat]? = nil
    var rowUpdate: TableRowUpdate?
    var automaticHeight = false
    var initialRow = 0
    var bottomInset: CGFloat = 0
    let reorder: TableReorder?
    @ViewBuilder let content: (Int) -> Row

    package func makeCoordinator() -> Coordinator {
        heights == nil ? Coordinator() : VariableHeightCoordinator()
    }

    package func makeNSView(context: Context) -> NSView {
        let table = reorder == nil ? NSTableView() : ReorderTableView()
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

    package func updateNSView(_ view: NSView, context: Context) {
        guard let table = (view as? NSTableView) ?? ((view as? NSScrollView)?.documentView as? NSTableView) else { return }
        let source = context.coordinator
        (table as? ReorderTableView)?.reorder = reorder
        let first = source.version == nil
        let versionChanged = source.version != version
        let interactionChanged = source.interactionEnabled != interactionEnabled || source.previewID != preview?.id
        let layoutChanged = versionChanged || interactionChanged || table.rowHeight != height || source.count != count
        guard layoutChanged || source.rowUpdate != rowUpdate else { return }
        source.rowUpdate = rowUpdate
        source.version = version
        source.count = count
        source.heights = heights
        source.interactionEnabled = interactionEnabled
        source.previewID = preview?.id
        source.row = { [store, content, interactionEnabled, preview] index in
            AnyView(content(index).id(index).environment(store)
                .environment(\.riffvelioInteractionEnabled, interactionEnabled)
                .environment(\.navigationPreview, preview)
                .buttonStyle(RiffvelioButtonStyle())
                .font(.riffvelioBody).foregroundStyle(Color.riffvelioText))
        }
        if !layoutChanged {
            if let rowUpdate, (0..<count).contains(rowUpdate.index) {
                SwipeTrace.record("table.reloadRow index=\(rowUpdate.index)")
                table.reloadData(forRowIndexes: IndexSet(integer: rowUpdate.index), columnIndexes: IndexSet(integer: 0))
            }
            return
        }
        table.rowHeight = height
        SwipeTrace.record("table.reload count=\(count) versionChanged=\(versionChanged) first=\(first)")
        table.reloadData()
        // Resolve estimated offsets before the outer scroll view positions mixed-height rows.
        if heights != nil {
            for index in 0..<count { _ = table.rect(ofRow: index) }
        }
        if first && initialRow > 0 && initialRow < count {
            table.scroll(NSPoint(x: 0, y: table.rect(ofRow: initialRow).minY))
        }
    }

    @MainActor package class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        static var cellID: NSUserInterfaceItemIdentifier { .init("row") }
        var version: Version?
        var rowUpdate: TableRowUpdate?
        var count = 0
        var heights: [CGFloat]?
        var interactionEnabled = true
        var previewID: UUID?

        var row: ((Int) -> AnyView)?

        package func numberOfRows(in tableView: NSTableView) -> Int { count }
        package func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

        package func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row index: Int) -> NSView? {
            guard let view = row?(index) else { return nil }
            if let host = tableView.makeView(withIdentifier: Self.cellID, owner: nil) as? NSHostingView<AnyView> {
                SwipeTrace.record("table.reuse row=\(index)")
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
