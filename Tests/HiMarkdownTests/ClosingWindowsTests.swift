import AppKit
import XCTest
@testable import HiMarkdown

/// What is left of a window that closed, and of an app that did not quit.
final class ClosingWindowsTests: HiddenWindowsTestCase {
    func testAClosedWindowIsReleasedWithItsDocuments() async throws {
        let kept = try await app.open(.files([try app.file("k.md", "Kept")]), showing: ["k.md"])
        weak var closed: DocumentWindow?
        do {
            let window = try await app.open(.files([try app.file("a.md", "First")]), showing: ["a.md"])
            closed = window
            XCTAssertTrue(try app.close(window))
            XCTAssertTrue(window.documents.isEmpty)
        }
        for _ in 0..<100 where closed != nil {
            autoreleasepool { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(closed)
        XCTAssertEqual(kept.names, ["k.md"])
    }

    func testAWindowThatClosesWhileItReadsAFileLeavesTheFileToOthers() async throws {
        let a = try app.file("a.md", "First")
        app.disk.holdNextLoad(of: a)
        app.windows.open(.files([a]))
        let window = try XCTUnwrap(app.windows.windows.last)
        try await app.waitForDebounce()
        XCTAssertTrue(try app.close(window))
        app.disk.letGo(a)
        try await app.waitForDebounce()
        XCTAssertNil(app.windows.owner(of: a))
        _ = try await app.open(.files([a]), showing: ["a.md"])
    }

    func testACanceledQuitKeepsEveryDraftAndTheNextOneDiscardsThem() async throws {
        let first = try await windowWithDraft("Draft one", beside: "a.md")
        let second = try await windowWithDraft("Draft two", beside: "b.md")
        let all = [first, second].compactMap(\.window)
        try await app.wait("both drafts are on the disk") { try self.app.recovery.loadAllRecoveryDrafts().count == 2 }

        app.unsavedChanges = [.discard, .cancel]
        XCTAssertEqual(WindowCloseGuardDelegate.requestApplicationClose(all) { _ in }, .terminateCancel)
        XCTAssertEqual(app.askedAboutUnsavedChanges, ["Draft one", "Draft two"])
        try app.type(" more", in: first)
        try await app.wait("the drafts are still there") {
            Set(try self.app.recovery.loadAllRecoveryDrafts().map(\.text)) == ["Draft one more", "Draft two"]
        }

        app.unsavedChanges = [.discard, .discard]
        XCTAssertEqual(WindowCloseGuardDelegate.requestApplicationClose(all) { _ in }, .terminateNow)
        app.windows.finishSessions()
        try await app.waitForDebounce()
        XCTAssertEqual(try app.recovery.loadAllRecoveryDrafts().count, 0, "nothing brings them back")
    }

    private func windowWithDraft(_ text: String, beside name: String) async throws -> DocumentWindow {
        let window = try await app.open(.files([try app.file(name, "Saved")]), showing: [name])
        app.command(.newHiMarkdownDocument, in: window)
        try await app.wait("the new tab is empty") {
            try window.documents.count == 2 && self.app.editor(in: window).string.isEmpty
        }
        try app.type(text, in: window)
        return window
    }
}
