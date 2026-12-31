import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class ReopeningWithEncodingTests: HiddenWindowsTestCase {
    func testDiscardedDraftNeverOverwritesTheReopenedFile() async throws {
        let file = try app.file("Plan.md", "Original")
        let window = try await app.open(.files([file]), showing: ["Plan.md"])
        let id = window.active?.sessionID
        app.chooseEncoding = { .utf8 }
        app.acceptsReopen = true

        try app.type(" draft", in: window)
        app.command(.reopenHiMarkdownWithEncoding, in: window)
        XCTAssertEqual(app.askedToDiscard, ["Original draft"])
        try await app.waitForDebounce()
        XCTAssertEqual(window.active?.sessionID, id)
        XCTAssertEqual(try app.editor(in: window).string, "Original")
        XCTAssertEqual(app.disk.savesBegun, [])
        XCTAssertEqual(app.text(of: file), "Original")
        XCTAssertTrue(try app.recovery.loadAllRecoveryDrafts().isEmpty)
    }

    func testCancellingDiscardKeepsTheEditAndItsPendingSave() async throws {
        let file = try app.file("Draft.md", "One")
        let window = try await app.open(.files([file]), showing: ["Draft.md"])
        app.chooseEncoding = { .windowsLatin1 }

        try app.type(" more", in: window)
        app.command(.reopenHiMarkdownWithEncoding, in: window)
        XCTAssertEqual(app.askedToDiscard, ["One more"])
        try await app.waitUntilSaved("One more", at: file, by: window)
        XCTAssertEqual(window.texts, ["One more"])
    }

    func testAMissingFileNeverAsksToDiscardTheOnlyCopy() async throws {
        let file = try app.file("Draft.md", "One")
        let window = try await app.open(.files([file]), showing: ["Draft.md"])
        app.chooseEncoding = { .utf8 }
        try app.type(" more", in: window)
        try FileManager.default.removeItem(at: file)
        app.command(.reopenHiMarkdownWithEncoding, in: window)
        try await app.wait("the read error was reported") { !self.app.reports.isEmpty }
        XCTAssertEqual(app.askedToDiscard, [])
        XCTAssertEqual(window.texts, ["One more"])
        XCTAssertTrue(try XCTUnwrap(window.active).isDirty)
        XCTAssertFalse(app.exists(file))
    }

    func testReopeningWaitsForAWriteThatAlreadyStarted() async throws {
        let file = try app.file("Notes.md", "Before")
        let window = try await app.open(.files([file]), showing: ["Notes.md"])
        var asked = 0
        app.chooseEncoding = {
            asked += 1
            return .windowsLatin1
        }
        app.disk.holdNextSave(of: file, beforeWriting: true)
        try app.type(" café", in: window)
        try await app.wait("the write has started") { self.app.disk.saving == ["Notes.md"] }

        app.command(.reopenHiMarkdownWithEncoding, in: window)
        XCTAssertEqual(asked, 0)
        app.disk.letGo(file)
        try await app.wait("the decoder sees the completed save") { window.active?.manualEncodingBaseline != nil }
        XCTAssertEqual(asked, 1)
        let bytes = try Data(contentsOf: file)
        XCTAssertEqual(window.active?.text, ManualTextEncoding.windowsLatin1.decode(bytes))
        XCTAssertEqual(app.text(of: file), "Before café")
        XCTAssertEqual(app.askedToDiscard, [])
    }
}
