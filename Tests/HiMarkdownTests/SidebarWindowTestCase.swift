import AppKit
import XCTest
@testable import HiMarkdown

/// Tests with a window whose sidebar shows a folder: `a/Plan.md` and `b/Other.md`, both open,
/// and the picture `a/map.png`.
class SidebarWindowTestCase: HiddenWindowsTestCase {
    let text = "![Map](map.png) and [notes](../b/Other.md)"

    func openTwo() async throws -> (DocumentWindow, SidebarOutlineView) {
        _ = try app.file("a/map.png", "")
        let files = [try app.file("a/Plan.md", text), try app.file("b/Other.md", "Other")]
        let window = try await app.open(
            .files(files, folder: app.folder(app.directory)), showing: ["Plan.md", "Other.md"]
        )
        func outline(in view: NSView?) -> SidebarOutlineView? {
            (view as? SidebarOutlineView) ?? view?.subviews.lazy.compactMap { outline(in: $0) }.first
        }
        // The second document brings the sidebar.
        try await app.wait("the sidebar") { outline(in: window.window?.contentView) != nil }
        return (window, try XCTUnwrap(outline(in: window.window?.contentView)))
    }

    func isEnabled(_ command: Selector, in outline: SidebarOutlineView) -> (Bool, title: String) {
        let item = NSMenuItem(title: "", action: command, keyEquivalent: "")
        return (outline.validateUserInterfaceItem(item), item.title)
    }

    /// Selects a file of the folder as the arrow keys do. Tabs of the same name stand above it.
    func select(_ name: String, in outline: SidebarOutlineView) throws {
        outline.window?.makeFirstResponder(outline)
        outline.selectRowIndexes([try row(name, in: outline)], byExtendingSelection: false)
        XCTAssertEqual(selection(in: outline), name)
    }

    func row(_ name: String, in outline: SidebarOutlineView) throws -> Int {
        try XCTUnwrap((0..<outline.numberOfRows).last { item(at: $0, in: outline)?.title == name })
    }

    /// The selected file or folder, and nil if a tab or nothing is selected.
    func selection(in outline: SidebarOutlineView) -> String? {
        item(at: outline.selectedRow, in: outline).flatMap { $0.isOnDisk ? $0.title : nil }
    }

    func names(in outline: SidebarOutlineView) -> [String] {
        (0..<outline.numberOfRows).compactMap { item(at: $0, in: outline) }.filter(\.isOnDisk).map(\.title)
    }

    private func item(at row: Int, in outline: SidebarOutlineView) -> SidebarItem? {
        outline.item(atRow: row) as? SidebarItem
    }

    @discardableResult
    func pressCommandDelete(in outline: SidebarOutlineView) -> Bool {
        outline.performKeyEquivalent(with: NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: outline.window?.windowNumber ?? 0, context: nil, characters: "\u{7F}",
            charactersIgnoringModifiers: "\u{7F}", isARepeat: false, keyCode: 51
        )!)
    }
}
