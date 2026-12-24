import EditorKit
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// A tap on `[[Page]]`: the note opens, a new one is made at most once, and nothing is
/// left of a new one that nobody has written.
@MainActor
final class LinkedNoteTests: NotesTestCase {
    func testANewNoteGoesAwayWithItsFoldersWhenNobodyWritesInIt() async throws {
        let index = try await open("Index.md", "[[plans/2027/Fresh page]]")
        XCTAssertTrue(index.controller.openLink(atCharacterIndex: 4))
        try await waitFor { openName == "Fresh page.md" }
        XCTAssertEqual(files, ["Index.md", "plans", "plans/2027", "plans/2027/Fresh page.md"])
        workspace.split.openDocument(root.appendingPathComponent("Index.md"))
        try await waitFor { files == ["Index.md"] }
    }

    func testANewNoteWithWordsStaysAndIsFoundAgain() async throws {
        let index = try await open("Index.md", "[[plans/Meeting: May]]")
        XCTAssertTrue(index.controller.openLink(atCharacterIndex: 4))
        try await waitFor { openName == "Meeting May.md" }
        let url = root.appendingPathComponent("plans/Meeting May.md")
        let note = try XCTUnwrap(workspace.split.openEditor(for: url))
        try await waitFor { note.isDocumentReady }
        note.controller.textView.insertText("Words")
        workspace.split.openDocument(root.appendingPathComponent("Index.md"))
        try await waitFor { openName == "Index.md" }
        let again = try XCTUnwrap(workspace.split.openEditor(for: root.appendingPathComponent("Index.md")))
        try await waitFor { again.isDocumentReady }
        XCTAssertTrue(again.controller.openLink(atCharacterIndex: 4))
        try await waitFor { openName == "Meeting May.md" }
        XCTAssertEqual(files, ["Index.md", "plans", "plans/Meeting May.md"])
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("Words"))
    }

    func testTwoQuickTapsMakeOneNote() async throws {
        let index = try await open("Index.md", "[[Fresh page]]")
        XCTAssertTrue(index.controller.openLink(atCharacterIndex: 4))
        XCTAssertTrue(index.controller.openLink(atCharacterIndex: 4))
        try await waitFor { openName == "Fresh page.md" }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(openName, "Fresh page.md")
        XCTAssertEqual(files, ["Fresh page.md", "Index.md"])
    }

    func testGoingBackEndsTheSearch() async throws {
        let index = try await open("Index.md", "[[Fresh page]]")
        XCTAssertTrue(index.controller.openLink(atCharacterIndex: 4))
        workspace.split.closeCurrentDocument()
        await index.linkSearch?.value
        try await waitFor { workspace.split.currentOpenDocumentURL == nil }
        try await waitFor { files == ["Index.md"] }
        XCTAssertNil(openName)
    }

    /// On a slow device, the system can say that the list is there when the next note is
    /// already on its way.
    func testOnlyGoingBackClosesANote() async throws {
        _ = try await open("Index.md", "Text")
        let other = try await open("Other.md", "Other")
        let split = workspace.split, list = try XCTUnwrap(split.rootBrowser.navigationController)
        try await waitFor { other.hasAppeared }
        split.navigationController(list, didShow: split.rootBrowser, animated: true)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(openName, "Other.md")
        list.popToRootViewController(animated: false)
        try await waitFor { openName == nil }
    }

    func testANoteThatIsNeverShownLeavesNothing() async throws {
        _ = try await open("Index.md", "Text")
        try write("# \n", to: "Dropped.md")
        try write("Other", to: "Other.md")
        // The first document is still being closed when the third one is asked for.
        workspace.split.openDocument(root.appendingPathComponent("Dropped.md"), newNote: NewNote())
        workspace.split.openDocument(root.appendingPathComponent("Other.md"))
        try await waitFor { openName == "Other.md" }
        try await waitFor { files == ["Index.md", "Other.md"] }
    }
}
