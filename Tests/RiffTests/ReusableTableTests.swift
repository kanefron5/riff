import AppKit
import RiffData
import SwiftUI
import XCTest
@testable import AppState
@testable import MusicUI
@testable import RiffDomain
@testable import SidebarFeature

final class ReusableTableTests: XCTestCase {
    func testSidebarCache() {
        let cache = ListCache<SidebarKey, [Page]>()
        let revision = UUID()
        func key(_ query: String) -> SidebarKey {
            SidebarKey(revision: revision, albumArtistsOnly: false, filter: nil, query: query,
                       sortByName: false, hasHistory: false)
        }
        let pages = cache.value(for: key("")) { [.tracks] }
        XCTAssertEqual(cache.value(for: key("")) { XCTFail("Cache miss"); return [] }, pages)
        XCTAssertEqual(cache.value(for: key("missing")) { [] }, [])
        XCTAssertEqual(cache.value(for: key("")) { [.favorites] }, [.favorites])
    }

    @MainActor func testLargeTableRecyclesViews() throws { try checkTable(embedded: false) }
    @MainActor func testEmbeddedTable() throws { try checkTable(embedded: true) }

    @MainActor func testMixedHeights() throws { try checkTable(embedded: true, mixed: true) }

    @MainActor func testKeyboardSelectionAndActivation() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(library: Library(directory: directory), systemIntegration: false)
        var activated: [Int] = []
        let list = ReusableTable(version: 1, count: 20, height: 50,
                                 onActivate: { activated.append($0) },
                                 acceptsSearchFocus: true, firstSelectableRow: 1) { Text(String($0)) }
        let host = NSHostingView(rootView: list.environment(store).frame(width: 320, height: 250))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 250),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func findTable(_ view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            return view.subviews.lazy.compactMap { findTable($0) }.first
        }
        let table = try XCTUnwrap(findTable(host))
        func press(_ code: UInt16) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code))
            table.keyDown(with: event)
        }
        try press(125)
        XCTAssertEqual(table.selectedRow, 1)
        try press(125)
        XCTAssertEqual(table.selectedRow, 2)
        try press(126)
        try press(36)
        XCTAssertEqual(activated, [1])
        for _ in 0..<18 { try press(125) }
        XCTAssertEqual(table.selectedRow, 19)
        XCTAssertTrue(table.visibleRect.intersects(table.rect(ofRow: 19)))
    }

    @MainActor private func checkTable(embedded: Bool, mixed: Bool = false) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(library: Library(directory: directory), systemIntegration: false)
        var requests = 0
        func row(_ index: Int) -> Text {
            requests += 1
            return Text(String(index))
        }
        let heights: [CGFloat]? = mixed ? (0..<10_000).map { $0.isMultiple(of: 2) ? 48 : 80 } : nil
        let list = ReusableTable(version: 1, count: 10_000, height: 64, embedded: embedded,
                                 heights: heights, initialRow: embedded ? 0 : 500) { row($0) }
        let root = Group {
            if embedded {
                ScrollView { VStack(spacing: 0) { Text("Header"); list.frame(height: 640000) } }
            } else { list }
        }.environment(store).frame(width: 320, height: 512)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 512),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func findTable(_ view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for child in view.subviews {
                if let table = findTable(child) { return table }
            }
            return nil
        }
        let table = try XCTUnwrap(findTable(host))
        XCTAssertEqual(table.numberOfRows, 10_000)
        XCTAssertEqual(table.rect(ofColumn: 0).width, 320, accuracy: 1)
        if mixed { XCTAssertEqual(table.rect(ofRow: 1).height, 80) }
        if !embedded { XCTAssertEqual(table.visibleRect.minY, 500 * 64, accuracy: 1) }
        var cells = [NSView]()
        for index in stride(from: 0, through: 9000, by: 500) {
            if embedded {
                table.enclosingScrollView?.documentView?.scroll(NSPoint(x: 0, y: index * 64))
                host.layoutSubtreeIfNeeded()
            } else { table.scrollRowToVisible(index) }
            table.layoutSubtreeIfNeeded()
            cells.append(try XCTUnwrap(table.view(atColumn: 0, row: index, makeIfNecessary: false), "row \(index) rect \(table.rect(ofRow: index)) visible \(table.visibleRect)"))
        }
        XCTAssertLessThan(Set(cells.map(ObjectIdentifier.init)).count, cells.count)
        XCTAssertLessThan(requests, 500)
    }
}
