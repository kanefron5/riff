import AppKit
import AppState
import RiffUI
import SwiftUI

@MainActor private final class KeyboardRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 2, dy: 1)
        NSColor.controlAccentColor.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        NSColor.controlAccentColor.setStroke()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        border.lineWidth = 1
        border.stroke()
    }
}

@MainActor private final class KeyboardTableView: NSTableView {
    private static weak var active: KeyboardTableView?
    private var monitor: Any?
    var acceptsSearchFocus = false
    var activate: ((Int) -> Void)?
    var firstSelectableRow = 0

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        if Self.active === self { Self.active = nil }
        guard window != nil, activate != nil else { return }
        Self.active = self
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            guard let self, let window = self.window, event.window === window, window.isKeyWindow else { return event }
            if event.type == .leftMouseDown {
                let point = self.convert(event.locationInWindow, from: nil)
                if self.visibleRect.contains(point), self.bounds.contains(point) {
                    Self.active = self
                    let row = self.row(at: point)
                    if row >= self.firstSelectableRow {
                        self.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                    }
                } else if Self.active === self {
                    Self.active = nil
                }
                return event
            }
            if self.acceptsSearchFocus, SearchKeyboardFocus.editing, event.keyCode == 125, self.numberOfRows > 0 {
                Self.active = self
                window.makeFirstResponder(self)
                self.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                self.scrollRowToVisible(0)
                return nil
            }
            guard !(window.firstResponder is NSTextView), !SearchKeyboardFocus.editing,
                  Self.active === self || window.firstResponder === self else { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let activate else { return false }
        switch event.keyCode {
        case 125, 126:
            guard numberOfRows > firstSelectableRow else { return false }
            let next = selectedRow < firstSelectableRow ? firstSelectableRow : min(numberOfRows - 1, max(firstSelectableRow, selectedRow + (event.keyCode == 125 ? 1 : -1)))
            selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
            scrollRowToVisible(next)
        case 36, 76:
            guard selectedRow >= firstSelectableRow, selectedRow < numberOfRows else { return false }
            activate(selectedRow)
        default:
            return false
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }
}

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
                 onActivate: ((Int) -> Void)? = nil,
                 acceptsSearchFocus: Bool = false,
                 firstSelectableRow: Int = 0,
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
        self.onActivate = onActivate
        self.acceptsSearchFocus = acceptsSearchFocus
        self.firstSelectableRow = firstSelectableRow
        self.content = content
    }

    @Environment(Store.self) private var store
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
    let onActivate: ((Int) -> Void)?
    let acceptsSearchFocus: Bool
    let firstSelectableRow: Int
    @ViewBuilder let content: (Int) -> Row

    package func makeCoordinator() -> Coordinator {
        heights == nil ? Coordinator() : VariableHeightCoordinator()
    }

    package func makeNSView(context: Context) -> NSView {
        let table = KeyboardTableView()
        table.activate = onActivate
        table.firstSelectableRow = firstSelectableRow
        table.acceptsSearchFocus = acceptsSearchFocus
        table.style = .plain
        table.usesAutomaticRowHeights = automaticHeight
        table.headerView = nil
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = onActivate == nil ? .none : .regular
        table.focusRingType = onActivate == nil ? .none : .default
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
        (table as? KeyboardTableView)?.activate = onActivate
        (table as? KeyboardTableView)?.firstSelectableRow = firstSelectableRow
        let first = source.version == nil
        let layoutChanged = source.version != version || table.rowHeight != height || source.count != count
        guard layoutChanged || source.rowUpdate != rowUpdate else { return }
        source.rowUpdate = rowUpdate
        source.version = version
        source.count = count
        source.heights = heights
        source.row = { [store, content] index in
            AnyView(content(index).id(index).environment(store).buttonStyle(RiffButtonStyle())
                .font(.riffBody).foregroundStyle(.white).environment(\.colorScheme, .dark))
        }
        if !layoutChanged {
            if let rowUpdate, (0..<count).contains(rowUpdate.index) {
                table.reloadData(forRowIndexes: IndexSet(integer: rowUpdate.index), columnIndexes: IndexSet(integer: 0))
            }
            return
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

    @MainActor package class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        static var cellID: NSUserInterfaceItemIdentifier { .init("row") }
        var version: Version?
        var rowUpdate: TableRowUpdate?
        var count = 0
        var heights: [CGFloat]?

        var row: ((Int) -> AnyView)?

        package func numberOfRows(in tableView: NSTableView) -> Int { count }
        package func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            guard let table = tableView as? KeyboardTableView else { return false }
            return table.activate != nil && row >= table.firstSelectableRow
        }

        package func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            guard (tableView as? KeyboardTableView)?.activate != nil else { return nil }
            return KeyboardRowView()
        }

        package func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row index: Int) -> NSView? {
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
