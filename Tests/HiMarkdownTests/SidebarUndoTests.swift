import AppKit
import XCTest
@testable import HiMarkdown

/// Undo while the sidebar has the keyboard: a file that was dragged by accident
/// returns, with its links as they were.
final class SidebarUndoTests: HiddenWindowsTestCase {
    private let text = "![Map](map.png) and [notes](../b/Other.md)"

    private func openTwo() async throws -> (DocumentWindow, SidebarOutlineView) {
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

    private func isEnabled(_ command: Selector, in outline: SidebarOutlineView) -> (Bool, title: String) {
        let item = NSMenuItem(title: "", action: command, keyEquivalent: "")
        return (outline.validateUserInterfaceItem(item), item.title)
    }

    func testAMovedFileReturnsWithItsLinks() async throws {
        let (window, outline) = try await openTwo()
        let old = app.url("a/Plan.md"), new = app.url("b/Plan.md")
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)

        let controller = try XCTUnwrap(outline.delegate as? SidebarListController)
        controller.actions.move([old], app.url("b"))
        XCTAssertEqual(app.text(of: new), "![Map](../a/map.png) and [notes](Other.md)")
        XCTAssertFalse(app.exists(old))
        let undo = isEnabled(#selector(SidebarOutlineView.undo), in: outline)
        XCTAssertTrue(undo.0)
        XCTAssertTrue(undo.title.contains(L("Move")), undo.title)

        outline.undo(nil)
        XCTAssertEqual(app.text(of: old), text)
        XCTAssertFalse(app.exists(new))
        XCTAssertEqual(window.documents.first?.fileURL?.path, old.path)
        XCTAssertEqual(window.texts.first, text)
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)

        XCTAssertTrue(isEnabled(#selector(SidebarOutlineView.redo), in: outline).0)
        outline.redo(nil)
        XCTAssertTrue(app.exists(new))
        XCTAssertEqual(window.documents.first?.fileURL?.path, new.path)
        XCTAssertEqual(app.reports, [])
    }

    /// The change waits until the document has been written, and is then filed under
    /// the command that asked for it.
    func testUndoDuringASave() async throws {
        let (window, outline) = try await openTwo()
        let controller = try XCTUnwrap(outline.delegate as? SidebarListController)
        let old = app.url("a/Plan.md"), new = app.url("b/Plan.md")
        controller.actions.showDocument(try XCTUnwrap(window.documents.first).sessionID)
        controller.actions.move([old], app.url("b"))
        try await app.wait("the editor has the new links") {
            try self.app.editor(in: window).string == "![Map](../a/map.png) and [notes](Other.md)"
        }

        app.disk.holdNextSave(of: new)
        try app.type("More. ", in: window)
        try await app.wait("the save has begun") { self.app.disk.saving == ["Plan.md"] }
        outline.undo(nil)
        XCTAssertTrue(app.exists(new))
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.redo), in: outline).0)
        outline.undo(nil)
        app.disk.letGo(new)
        try await app.wait("the file is back") { self.app.exists(old) && !self.app.exists(new) }

        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)
        outline.redo(nil)
        try await app.wait("the file is moved again") { self.app.exists(new) && !self.app.exists(old) }
        XCTAssertEqual(app.reports, [])
    }

    func testAnotherCommandWithTheFileEndsItsHistory() async throws {
        let (_, outline) = try await openTwo()
        let controller = try XCTUnwrap(outline.delegate as? SidebarListController)
        controller.actions.move([app.url("a/Plan.md")], app.url("b"))
        app.rename(app.url("b/Other.md"), to: "Different")
        XCTAssertTrue(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)
        app.rename(app.url("b/Plan.md"), to: "Itinerary")
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)

        controller.actions.move([app.url("b/Itinerary.md")], app.url("a"))
        XCTAssertTrue(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)
        app.windows.forgetMoves(at: app.url("a"))
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0, "it went to the Trash")
    }

    func testAFileThatIsGoneCannotReturn() async throws {
        let (_, outline) = try await openTwo()
        let controller = try XCTUnwrap(outline.delegate as? SidebarListController)
        controller.actions.move([app.url("a/map.png")], app.url("b"))
        XCTAssertTrue(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)
        try FileManager.default.removeItem(at: app.url("b/map.png"))
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)
    }

    /// They move together and return together, so no link is wrong in between.
    func testDocumentsThatLinkToEachOtherMoveTogether() async throws {
        let (_, outline) = try await openTwo()
        let controller = try XCTUnwrap(outline.delegate as? SidebarListController)
        let first = try app.file("a/First.md", "[second](Second.md)")
        let second = try app.file("a/Second.md", "[first](First.md)\r\n\r\nEnd\r\n")
        let picture = app.url("a/map.png")
        _ = try app.file("a/First.md", "[second](Second.md) ![map](map.png)")
        // One from another folder, and a folder with a file that was selected, too.
        let third = try app.file("c/Third.md", "[first](../a/First.md) [in](deep/In.md)")
        let inner = try app.file("c/deep/In.md", "[third](../Third.md)")
        controller.actions.move([first, second, third, app.url("c/deep"), inner], app.url("b"))
        func expectTogether(line: UInt = #line) {
            XCTAssertEqual(app.text(of: app.url("b/First.md")), "[second](Second.md) ![map](../a/map.png)", line: line)
            XCTAssertEqual(app.text(of: app.url("b/Second.md")), "[first](First.md)\r\n\r\nEnd\r\n", line: line)
            XCTAssertEqual(app.text(of: app.url("b/Third.md")), "[first](First.md) [in](deep/In.md)", line: line)
            XCTAssertEqual(app.text(of: app.url("b/deep/In.md")), "[third](../Third.md)", line: line)
        }
        expectTogether()
        outline.undo(nil)
        XCTAssertEqual(app.text(of: first), "[second](Second.md) ![map](map.png)")
        XCTAssertEqual(app.text(of: second), "[first](First.md)\r\n\r\nEnd\r\n")
        XCTAssertEqual(app.text(of: third), "[first](../a/First.md) [in](deep/In.md)")
        XCTAssertEqual(app.text(of: inner), "[third](../Third.md)")
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)
        outline.redo(nil)
        expectTogether()

        // What somebody has written since then is kept, and its links are found again.
        _ = try app.file("b/First.md", "[second](Second.md) ![map](../a/map.png) and more")
        outline.undo(nil)
        XCTAssertEqual(app.text(of: first), "[second](Second.md) ![map](map.png) and more")
        XCTAssertEqual(app.reports, [])
        XCTAssertTrue(app.exists(picture))
    }

    /// Nothing is left half done.
    func testAllFilesMoveOrNone() async throws {
        let (_, outline) = try await openTwo()
        let controller = try XCTUnwrap(outline.delegate as? SidebarListController)
        let first = try app.file("a/First.md", "[plan](Plan.md)"), other = try app.file("a/Other.md", "Mine")
        controller.actions.move([first, other], app.url("b"))
        XCTAssertEqual(app.reports.count, 1)
        XCTAssertEqual(app.text(of: first), "[plan](Plan.md)")
        XCTAssertEqual(app.text(of: other), "Mine")
        XCTAssertEqual(app.text(of: app.url("b/Other.md")), "Other")
        XCTAssertFalse(app.exists(app.url("b/First.md")))
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)

        // One of them goes to the Trash later. The others can still return.
        let second = try app.file("a/Second.md", "")
        controller.actions.move([first, second], app.url("b"))
        app.windows.forgetMoves(at: app.url("b/Second.md"))
        try FileManager.default.removeItem(at: app.url("b/Second.md"))
        outline.undo(nil)
        XCTAssertEqual(app.text(of: first), "[plan](Plan.md)")
    }

    /// Nobody can tell which file an old encoding names, so it is reported.
    func testAnOldEncodingIsReportedOnceAndReturnsUnchanged() async throws {
        let (_, outline) = try await openTwo()
        let controller = try XCTUnwrap(outline.delegate as? SidebarListController)
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        ))
        let bytes = try XCTUnwrap("![x](地图.png) 旅行计划".data(using: encoding))
        _ = try app.file("a/地图.png", "")
        let old = app.url("a/Old.md"), new = app.url("b/Old.md")
        try bytes.write(to: old)
        controller.actions.move([old], app.url("b"))
        XCTAssertEqual(try Data(contentsOf: new), bytes)
        XCTAssertEqual(app.reports.count, 1)
        outline.undo(nil)
        XCTAssertEqual(try Data(contentsOf: old), bytes)
        XCTAssertEqual(app.reports.count, 1, "its links are right again")
    }

    func testANewNameIsTakenBackAndATakenNameIsReported() async throws {
        let (_, outline) = try await openTwo()
        let controller = try XCTUnwrap(outline.delegate as? SidebarListController)
        app.newName = "Itinerary"
        controller.actions.rename(app.url("a/Plan.md"))
        XCTAssertTrue(app.exists(app.url("a/Itinerary.md")))

        // Meanwhile another app has made a file with the old name.
        _ = try app.file("a/Plan.md", "Another")
        outline.undo(nil)
        XCTAssertEqual(app.reports.count, 1)
        XCTAssertEqual(app.text(of: app.url("a/Plan.md")), "Another")
        XCTAssertEqual(app.text(of: app.url("a/Itinerary.md")), text)
    }

    /// The change before it began at the place where this one ends, and somebody
    /// else has a file there now.
    func testNothingElseIsMovedAfterAnUndoThatWasNotPossible() async throws {
        let (_, outline) = try await openTwo()
        let controller = try XCTUnwrap(outline.delegate as? SidebarListController)
        try FileManager.default.createDirectory(at: app.url("c"), withIntermediateDirectories: true)
        controller.actions.move([app.url("a/Plan.md")], app.url("b"))
        controller.actions.move([app.url("b/Plan.md")], app.url("c"))
        let foreign = try app.file("b/Plan.md", "Another")
        outline.undo(nil)
        // It first waits until the links to what has moved are up to date.
        try await app.wait("the report") { !self.app.reports.isEmpty }
        XCTAssertEqual(app.reports.count, 1)
        XCTAssertFalse(isEnabled(#selector(SidebarOutlineView.undo), in: outline).0)
        outline.undo(nil)
        XCTAssertEqual(app.text(of: foreign), "Another")
        XCTAssertFalse(app.exists(app.url("a/Plan.md")))
        XCTAssertTrue(app.exists(app.url("c/Plan.md")))
    }
}
