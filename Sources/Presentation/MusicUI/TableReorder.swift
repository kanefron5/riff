import AppKit

package struct TableReorder {
    let revision: UUID
    let firstRow: Int
    let trailingInset: CGFloat
    let click: (Int) -> Void
    let move: (Int, Int) -> Void

    package init(revision: UUID, firstRow: Int, trailingInset: CGFloat, click: @escaping (Int) -> Void, move: @escaping (Int, Int) -> Void) {
        self.revision = revision
        self.firstRow = firstRow
        self.trailingInset = trailingInset
        self.click = click
        self.move = move
    }
}

final class ReorderTableView: NSTableView {
    var reorder: TableReorder?

    // Leave the trailing action and context menu with SwiftUI.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        guard hit != nil, let reorder, let event = NSApp.currentEvent,
              event.type == .leftMouseDown, !event.modifierFlags.contains(.control),
              window != nil else { return hit }
        let start = convert(event.locationInWindow, from: nil)
        let source = row(at: start)
        guard source >= reorder.firstRow, start.x < bounds.maxX - reorder.trailingInset else { return hit }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        let source = row(at: start)
        guard let reorder, source >= reorder.firstRow, let window else {
            super.mouseDown(with: event)
            return
        }
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            guard self.reorder?.revision == reorder.revision else { return }
            let p = convert(next.locationInWindow, from: nil)
            if next.type == .leftMouseUp {
                if row(at: p) == source { reorder.click(source) }
                return
            }
            if hypot(p.x - start.x, p.y - start.y) >= 4 {
                trackDrag(source, start: start, revision: reorder.revision, event: next)
                return
            }
        }
    }

    private func trackDrag(_ source: Int, start: NSPoint, revision: UUID, event: NSEvent) {
        guard let window, let cell = view(atColumn: 0, row: source, makeIfNecessary: false),
              let bitmap = cell.bitmapImageRepForCachingDisplay(in: cell.bounds) else { return }
        cell.cacheDisplay(in: cell.bounds, to: bitmap)
        let image = NSImage(size: cell.bounds.size)
        image.addRepresentation(bitmap)
        let frame = rect(ofRow: source)
        let preview = NSImageView(frame: frame.insetBy(dx: 4, dy: 1))
        preview.wantsLayer = true
        preview.layer?.backgroundColor = NSColor(white: 0.19, alpha: 0.98).cgColor
        preview.layer?.cornerRadius = 7
        preview.image = image
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor.systemGreen.cgColor
        addSubview(preview)
        addSubview(line)
        cell.alphaValue = 0.25
        defer {
            preview.removeFromSuperview()
            line.removeFromSuperview()
            cell.alphaValue = 1
        }
        var current = event
        while let reorder, reorder.revision == revision {
            if current.type == .keyDown && current.keyCode == 53 { return }
            if current.type == .leftMouseDragged { _ = autoscroll(with: current) }
            let y = convert(current.locationInWindow, from: nil).y
            let target = min(numberOfRows, max(reorder.firstRow, Int((y / rowHeight).rounded())))
            let changed = target != source && target != source + 1
            if current.type == .leftMouseUp {
                if changed && visibleRect.contains(convert(current.locationInWindow, from: nil)) {
                    reorder.move(source, target)
                }
                return
            }
            preview.setFrameOrigin(NSPoint(x: 4, y: frame.minY + y - start.y + 1))
            line.frame = NSRect(x: 8, y: CGFloat(target) * rowHeight - 1, width: bounds.width - 16, height: 2)
            line.isHidden = !changed
            guard let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) else { return }
            current = next
        }
    }
}
