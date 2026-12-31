import AppKit
import XCTest
@testable import HiMarkdown

/// Text that an input method is still composing belongs to the document. A
/// command that takes the document away, or its text, confirms it first.
final class UnconfirmedCompositionTests: HiddenWindowsTestCase {
    private let composed = "\u{4F60}\u{597D}"
    private var expected: String { "Second " + composed }

    /// A composition in the front tab, right at the end of the text.
    private func composingTabs() async throws -> (window: DocumentWindow, a: URL, b: URL, idOfB: UUID) {
        let tabs = try await twoTabs("First", "Second ")
        try app.compose(composed, in: tabs.window)
        return tabs
    }

    /// AppKit does not report marked text as a change, so the document still has
    /// the text from before. That must not come back into the editor.
    func testAnUpdateOfTheWindowLeavesItAlone() async throws {
        let (window, a, b, _) = try await composingTabs()
        let editor = try app.editor(in: window)
        try await app.waitForDebounce()
        app.rename(a, to: "c.md")
        try await app.waitForDebounce()
        XCTAssertEqual(window.names, ["c.md", "b.md"])
        XCTAssertEqual(editor.string, expected)
        XCTAssertTrue(editor.hasMarkedText(), "the person is still choosing")
        XCTAssertEqual(app.text(of: b), "Second ", "nothing half finished is saved")

        editor.insertText(composed, replacementRange: NSRange(location: NSNotFound, length: 0))
        try await app.wait("the confirmed text is saved") { self.app.text(of: b) == self.expected }
    }

    func testAFileThatFinishesOpeningDuringPinyinDoesNotCommitTheSpelling() async throws {
        let (window, _, b, id) = try await twoTabs("First", "Second ")
        let other = try app.file("other.md", "Third")
        app.disk.holdNextLoad(of: other)
        defer { app.disk.letGo(other) }
        app.command(.openHiMarkdownFileURL, in: window, object: other)
        try app.compose("nihao", in: window)
        app.disk.letGo(other)

        try await app.wait("the requested file opens in a background tab") { window.names.contains("other.md") }
        XCTAssertEqual(window.active?.sessionID, id)
        XCTAssertEqual(window.active?.text, "Second ")
        let editor = try app.editor(in: window)
        guard editor.hasMarkedText() else { return XCTFail("The candidate window was dismissed") }
        XCTAssertEqual(editor.string, "Second nihao")
        XCTAssertEqual(app.text(of: b), "Second ")
        editor.insertText(composed, replacementRange: NSRange(location: NSNotFound, length: 0))
        try await app.waitUntilSaved(expected, at: b, by: window)
        XCTAssertEqual(app.text(of: other), "Third")
    }

    func testLeavingTheEditorKeepsIt() async throws {
        let (window, _, b, _) = try await composingTabs()
        let editor = try app.editor(in: window)
        window.window?.makeFirstResponder(nil)
        editor.unmarkText()
        try await app.wait("it is saved") { self.app.text(of: b) == self.expected }
        XCTAssertEqual(editor.string, expected)
    }

    func testItMovesToAnotherWindow() async throws {
        let (source, _, b, id) = try await composingTabs()
        let target = try await app.open(.document(id), showing: ["b.md"])
        XCTAssertEqual(target.texts, [expected])
        XCTAssertEqual(source.names, ["a.md"])
        try await app.wait("it is saved") { self.app.text(of: b) == self.expected }
        XCTAssertEqual(source.names, ["a.md"], "the document does not come back to its old window")
        XCTAssertEqual(try app.editor(in: source).string, "First")
    }

    func testAfterAWhileItStillMoves() async throws {
        let (source, _, _, id) = try await composingTabs()
        try await app.waitForDebounce()
        let target = try await app.open(.document(id), showing: ["b.md"])
        try await app.waitForDebounce()
        XCTAssertEqual(target.texts, [expected])
        XCTAssertEqual(source.names, ["a.md"])
    }

    func testClosingItsTabAsksAboutItAndSavesIt() async throws {
        let (window, _, b, _) = try await composingTabs()
        app.unsavedChanges = [.save]
        app.command(.closeHiMarkdownDocument, in: window)
        XCTAssertEqual(app.askedAboutUnsavedChanges, [expected])
        XCTAssertEqual(app.text(of: b), expected)
        try await app.waitForDebounce()
        XCTAssertEqual(window.names, ["a.md"], "a closed tab does not come back")
        XCTAssertEqual(try app.editor(in: window).string, "First")
    }

    func testATabClosedWithoutSavingStaysClosed() async throws {
        let (window, _, b, _) = try await composingTabs()
        app.unsavedChanges = [.discard]
        app.command(.closeHiMarkdownDocument, in: window)
        try await app.waitForDebounce()
        XCTAssertEqual(window.names, ["a.md"])
        XCTAssertEqual(app.text(of: b), "Second ")
        XCTAssertEqual(try app.recovery.loadAllRecoveryDrafts().count, 0)
    }

    func testClosingTheWindowAsksAboutIt() async throws {
        let (window, _, _, _) = try await composingTabs()
        app.unsavedChanges = [.cancel]
        XCTAssertFalse(try app.close(window))
        XCTAssertEqual(app.askedAboutUnsavedChanges, [expected])
        XCTAssertEqual(window.texts, ["First", expected], "nothing is lost when the window stays")
    }

    func testChangingTheTabKeepsIt() async throws {
        let (window, _, b, _) = try await composingTabs()
        app.command(.switchToPreviousHiMarkdownTab, in: window)
        XCTAssertEqual(window.active?.displayName, "a.md")
        try await app.wait("it is saved") { self.app.text(of: b) == self.expected }
        XCTAssertEqual(window.active?.displayName, "a.md", "the other tab stays in front")
        XCTAssertEqual(try app.editor(in: window).string, "First")
    }

    func testSaveSavesIt() async throws {
        let (window, _, b, _) = try await composingTabs()
        app.command(.saveHiMarkdownDocument, in: window)
        XCTAssertEqual(app.text(of: b), expected)
        XCTAssertFalse(try app.editor(in: window).hasMarkedText(), "the next key must not replace saved text")
    }

    func testSaveAllSavesIt() async throws {
        let (window, _, b, _) = try await composingTabs()
        app.command(.saveAllHiMarkdownDocuments, in: window)
        XCTAssertEqual(app.text(of: b), expected)
    }

    func testARenameTakesItAlong() async throws {
        let (window, _, b, _) = try await composingTabs()
        app.rename(b, to: "c.md")
        XCTAssertEqual(window.names, ["a.md", "c.md"])
        XCTAssertEqual(window.active?.text, expected)
        try await app.wait("it is saved at the new place") { self.app.text(of: self.app.url("c.md")) == self.expected }
        XCTAssertFalse(app.exists(b))
        try app.type("!", in: window)
        XCTAssertEqual(window.active?.text, expected + "!", "writing goes on after it")
    }
}
