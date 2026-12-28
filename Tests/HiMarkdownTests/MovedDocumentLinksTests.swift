import AppKit
import XCTest
@testable import HiMarkdown

/// Relative links lead to the same files after their document has been moved.
final class MovedDocumentLinksTests: HiddenWindowsTestCase {
    private let plan = """
    # Plan

    ![Map](map.png) and [notes](../b/Other.md#part), then [here](#plan).

    `[code](map.png)`
    """
    private let movedPlan = """
    # Plan

    ![Map](../../a/map.png) and [notes](../../b/Other.md#part), then [here](#plan).

    `[code](map.png)`
    """

    /// What the links lead to.
    private func addTargets() throws {
        for path in ["a/map.png", "b/Other.md", "b/x.md", "b/x.png"] { _ = try app.file(path, "") }
    }

    private func open(_ path: String, _ text: String) async throws -> DocumentWindow {
        try addTargets()
        let file = try app.file(path, text)
        let window = try await app.open(.files([file]), showing: [file.lastPathComponent])
        try await app.wait("the file is in the editor") { try self.app.editor(in: window).string == text }
        return window
    }

    private func moveFront(_ window: DocumentWindow, into folder: String) async throws -> URL {
        let new = app.url(folder).appendingPathComponent(try XCTUnwrap(window.active?.displayName))
        try FileManager.default.createDirectory(at: app.url(folder), withIntermediateDirectories: true)
        app.newFolder = app.url(folder)
        app.command(.moveHiMarkdownDocument, in: window)
        try await app.wait("the document is at its new place") { window.active?.fileURL?.path == new.path }
        return new
    }

    func testTheWindowTheFileAndTheCaretFollow() async throws {
        let window = try await open("a/Plan.md", plan)
        let editor = try app.editor(in: window)
        editor.setSelectedRange((plan as NSString).range(of: "then"))

        let new = try await moveFront(window, into: "c/deep")
        try await app.wait("the editor has the new links") { editor.string == self.movedPlan }
        XCTAssertEqual((editor.string as NSString).substring(with: editor.selectedRange()), "then")
        XCTAssertEqual(app.text(of: new), movedPlan)
        XCTAssertEqual(window.active?.isDirty, false)

        try await app.waitForDebounce()
        try app.type(" More.", in: window)
        try await app.wait("saving goes on") { self.app.text(of: new) == self.movedPlan + " More." }
        XCTAssertEqual(app.disk.savesBegun, ["Plan.md"], "the move itself needs no save")
        XCTAssertEqual(app.reports, [])
    }

    func testTextThatIsNotSavedStaysUnsavedAndTheFileFollowsToo() async throws {
        let window = try await open("a/Plan.md", plan)
        app.disk.holdNextSave(of: app.url("a/Plan.md"), beforeWriting: true)
        try app.type(" More.", in: window)
        let new = try await moveFront(window, into: "c/deep")

        XCTAssertEqual(app.text(of: new), movedPlan)
        XCTAssertEqual(window.texts, [movedPlan + " More."])
        XCTAssertEqual(window.active?.isDirty, true)
        app.disk.letGo(new)
        try await app.wait("it is saved") { self.app.text(of: new) == self.movedPlan + " More." }
        XCTAssertEqual(app.reports, [])
    }

    func testEveryDocumentInAMovedFolderFollows() async throws {
        let window = try await open("a/open.md", "[out](../b/x.md) [in](closed.md)")
        _ = try app.file("a/closed.md", "[out](../b/x.md) [in](open.md) [round](../a/open.md)")
        _ = try app.file("a/inner/deep.md", "[in](../closed.md) ![out](../../b/x.png)")
        _ = try app.file("a/encoded.md", "[out](%2e%2E/b/x.md)")
        _ = try app.file("a/notes.txt2", "[out](../b/x.md)")
        let outside = try app.file("b/real.md", "[near](../a/open.md)")
        try FileManager.default.createSymbolicLink(at: app.url("a/link.md"), withDestinationURL: outside)
        let bytes = Data([0x5B, 0x61, 0x5D, 0x28, 0x2E, 0x2E, 0x2F, 0x62, 0x29, 0xE9])
        try bytes.write(to: app.url("a/latin.md"))
        let windows = Data([0xFF, 0xFE]) + "[out](../b/x.md)\r\n\r\nEnd\r\n".data(using: .utf16LittleEndian)!
        try windows.write(to: app.url("a/windows.md"))

        try FileManager.default.createDirectory(at: app.url("c/d"), withIntermediateDirectories: true)
        app.move(app.url("a"), into: app.url("c/d"))
        try await app.wait("the folder is at its new place") { window.active?.fileURL == self.app.url("c/d/a/open.md") }

        XCTAssertEqual(app.text(of: app.url("c/d/a/open.md")), "[out](../../../b/x.md) [in](closed.md)")
        XCTAssertEqual(window.texts, ["[out](../../../b/x.md) [in](closed.md)"])
        XCTAssertEqual(
            app.text(of: app.url("c/d/a/closed.md")), "[out](../../../b/x.md) [in](open.md) [round](../a/open.md)"
        )
        XCTAssertEqual(
            app.text(of: app.url("c/d/a/inner/deep.md")), "[in](../closed.md) ![out](../../../../b/x.png)"
        )
        XCTAssertEqual(app.text(of: app.url("c/d/a/encoded.md")), "[out](../../../a/%2e%2E/b/x.md)")
        XCTAssertEqual(app.text(of: app.url("c/d/a/notes.txt2")), "[out](../b/x.md)")
        XCTAssertEqual(app.text(of: outside), "[near](../a/open.md)", "a link to a file elsewhere has not moved")
        XCTAssertEqual(try Data(contentsOf: app.url("c/d/a/latin.md")), bytes)
        XCTAssertEqual(
            try Data(contentsOf: app.url("c/d/a/windows.md")),
            Data([0xFF, 0xFE]) + "[out](../../../b/x.md)\r\n\r\nEnd\r\n".data(using: .utf16LittleEndian)!
        )
        XCTAssertEqual(app.reports.count, 1)
        XCTAssertTrue(app.reports[0].hasSuffix(": latin.md"), app.reports[0])
    }

    func testAFileThatNoWindowShowsFollowsAlone() async throws {
        try addTargets()
        app.move(try app.file("a/Plan.md", plan), into: app.url("b"))
        XCTAssertEqual(
            app.text(of: app.url("b/Plan.md")),
            plan.replacingOccurrences(of: "![Map](map.png)", with: "![Map](../a/map.png)")
                .replacingOccurrences(of: "../b/Other.md", with: "Other.md")
        )
        XCTAssertEqual(app.reports, [])
    }

    /// It can mean a file at the new place, or an address on a website.
    func testALinkWithoutAFileStaysAsItIs() async throws {
        let first = try app.file("a/First.md", "[second](Second.md) [issues](../../issues)")
        let second = try app.file("a/Second.md", "[first](First.md) [later](later.md)")
        try FileManager.default.createDirectory(at: app.url("b"), withIntermediateDirectories: true)
        app.move(first, into: app.url("b"))
        XCTAssertEqual(app.text(of: app.url("b/First.md")), "[second](../a/Second.md) [issues](../../issues)")
        app.move(second, into: app.url("b"))
        XCTAssertEqual(app.text(of: app.url("b/Second.md")), "[first](First.md) [later](later.md)")
    }

    func testTheFileBehindALinkInTheFolderFollowsWhenTheLinkIsOpen() async throws {
        let text = "[out](../b/x.md)", moved = "[out](../../b/x.md)"
        try addTargets()
        _ = try app.file("project/AGENTS.md", text)
        let link = app.url("project/CLAUDE.md")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "AGENTS.md")
        let window = try await app.open(.files([link]), showing: ["CLAUDE.md"])
        try FileManager.default.createDirectory(at: app.url("c"), withIntermediateDirectories: true)
        app.move(app.url("project"), into: app.url("c"))
        XCTAssertEqual(app.text(of: app.url("c/project/AGENTS.md")), moved)
        XCTAssertEqual(window.texts, [moved])
        XCTAssertEqual(window.active?.isDirty, false)
        let type = try FileManager.default.attributesOfItem(atPath: app.url("c/project/CLAUDE.md").path)[.type]
        XCTAssertEqual(type as? FileAttributeType, .typeSymbolicLink)
        XCTAssertEqual(app.reports, [])
    }

    func testDocumentsBehindALinkToAFolderHaveNotMoved() async throws {
        try addTargets()
        let text = "[up](../a/map.png)", file = try app.file("b/there.md", text)
        try FileManager.default.createDirectory(at: app.url("c/d"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: app.url("a/shortcut"), withDestinationURL: app.url("b"))
        app.move(app.url("a/shortcut"), into: app.url("c/d"))
        XCTAssertEqual(app.text(of: file), text)
        XCTAssertEqual(app.text(of: app.url("c/d/shortcut/there.md")), text)
    }

    func testAFileThatTwoWindowsKnowChangesOnce() async throws {
        let first = try await open("a/Plan.md", plan)
        app.command(.closeHiMarkdownDocument, in: first)
        try await app.wait("its tab is closed") { first.names != ["Plan.md"] }
        let second = try await app.open(.files([app.url("a/Plan.md")]), showing: ["Plan.md"])
        let new = try await moveFront(second, into: "c/deep")
        XCTAssertEqual(app.text(of: new), movedPlan)
        XCTAssertEqual(second.texts, [movedPlan])
        // The closed tab has the new links as well, and nothing to save.
        app.command(.closeHiMarkdownDocument, in: second)
        app.command(.reopenClosedHiMarkdownDocument, in: first)
        try await app.wait("the tab is back") { first.texts == [self.movedPlan] }
        XCTAssertEqual(first.active?.isDirty, false)
        try await app.waitForDebounce()
        XCTAssertEqual(app.text(of: new), movedPlan)
    }

    func testANewNameOfAFolderChangesOnlyLinksThatNameIt() async throws {
        let text = "[out](../b/x.md) [in](y.md) [round](../a/y.md)"
        let window = try await open("a/open.md", text)
        app.rename(app.url("a"), to: "z")
        try await app.wait("it has the new name") { window.active?.fileURL == self.app.url("z/open.md") }
        XCTAssertEqual(app.text(of: app.url("z/open.md")), "[out](../b/x.md) [in](y.md) [round](y.md)")
    }

    func testAFileThatCannotBeWrittenIsReported() async throws {
        try addTargets()
        _ = try app.file("a/free.md", "[out](../b/x.md)")
        let locked = try app.file("a/locked/note.md", "[out](../../b/x.md)")
        _ = try app.file("a/locked/plain.md", "No links here...")
        let files = FileManager.default
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.deletingLastPathComponent().path)
        let new = app.url("c/a/locked")
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: new.path) }
        try files.createDirectory(at: app.url("c"), withIntermediateDirectories: true)

        app.move(app.url("a"), into: app.url("c"))
        try await app.wait("it is reported") { self.app.reports.count == 1 }
        XCTAssertTrue(app.reports[0].contains("note.md"), app.reports[0])
        XCTAssertFalse(app.reports[0].contains("plain.md"), app.reports[0])
        XCTAssertEqual(app.text(of: app.url("c/a/free.md")), "[out](../../b/x.md)")
        XCTAssertEqual(app.text(of: new.appendingPathComponent("note.md")), "[out](../../b/x.md)")
    }
}
