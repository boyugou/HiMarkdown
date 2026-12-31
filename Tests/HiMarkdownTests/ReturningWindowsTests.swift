import AppKit
import XCTest
@testable import HiMarkdown

/// Windows that come back at the next launch, when their files have changed
/// their places or are asked for in another way at the same time.
final class ReturningWindowsTests: HiddenWindowsTestCase {
    func testActiveAliasRestoresTheFirstTabForThatFileInTheOriginalOrder() async throws {
        let first = try app.file("first.md", "First")
        let middle = try app.file("middle.md", "Middle")
        let last = try app.file("last.md", "Last")
        let alias = app.url("alias.md")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: middle)
        let id = UUID()
        let paths = [first, middle, app.url("gone.md"), last, alias, last]
        let session = WindowSession(tabs: paths.map { .init(path: $0.path) }, activeTab: 4)
        WindowSessionStore(file: app.sessionFile).finish([id: session])
        app.relaunch()

        let returned = try app.returnWindow(id)
        try await waitForStart(of: [returned])
        XCTAssertEqual(returned.names, ["first.md", "middle.md", "last.md"])
        XCTAssertEqual(returned.active?.text, "Middle")
    }

    /// Outside the app, one open file was moved over another open one.
    func testTwoReturningTabsNeverShowOneFile() async throws {
        let draft = try app.file("draft.md", "Draft"), final = try app.file("final.md", "Final")
        let window = try await app.open(.files([draft, final]), showing: ["draft.md", "final.md"])
        app.windows.finishSessions()
        app.relaunch()
        try FileManager.default.removeItem(at: final)
        try FileManager.default.moveItem(at: draft, to: final)

        let returned = try app.returnWindow(window.id)
        try await waitForStart(of: [returned])
        XCTAssertEqual(returned.names, ["final.md"])
        try app.type(" typed", in: returned)
        try await app.wait("it is saved") { self.app.text(of: final) == "Draft typed" }
    }

    /// The person opened the file, and wrote in it, before the tabs were back.
    func testAFileWithUnsavedTextStaysTheOnlyOneWhenItsTabReturns() async throws {
        let a = try app.file("a.md", "First"), b = try app.file("b.md", "Second")
        let id = try await app.open(.files([a, b]), showing: ["a.md", "b.md"]).id
        app.windows.finishSessions()
        app.relaunch()
        app.disk.holdNextLoad(of: a)
        let returned = try app.returnWindow(id)
        try await app.wait("the window reads its files") { returned.returningSession != nil }
        app.command(.openHiMarkdownFileURL, in: returned, object: b)
        try await app.wait("the file is open") { returned.names == ["b.md"] }
        try app.type(" and more", in: returned)
        app.disk.letGo(a)
        try await waitForStart(of: [returned])
        XCTAssertEqual(returned.names, ["b.md", "a.md"])
        XCTAssertEqual(returned.active?.text, "Second and more")
        try await app.wait("it is saved") { self.app.text(of: b) == "Second and more" }
    }

    func testAFileOfAnotherWindowLeavesNoEmptyTab() async throws {
        let (first, second, a, b) = try await twoSessions()
        let other = try app.returnWindow(second)
        try await app.wait("the other window is back") { other.names == ["b.md", "c.md"] }
        app.disk.holdNextLoad(of: a)
        let window = try app.returnWindow(first)
        try await app.wait("the window reads its files") { window.returningSession != nil }
        app.command(.openHiMarkdownFileURL, in: window, object: b)
        app.disk.letGo(a)
        try await waitForStart(of: [window])
        XCTAssertEqual(window.names, ["a.md"])
    }

    /// A launch by a double-click on a file that the session has, too.
    func testAFileOpenedFromTheFinderAtLaunchIsInFront() async throws {
        let (first, second, _, b) = try await twoSessions()
        let other = try app.returnWindow(second)
        try await waitForStart(of: [other])
        PendingExternalOpenURLs.shared.enqueue([b])
        let window = try app.returnWindow(first)
        try await waitForStart(of: [window])
        try await app.wait("the window with the file shows it") {
            other.active?.displayName == "b.md" && self.app.broughtForward.last === other.window
        }
        XCTAssertEqual(window.names, ["a.md"])
    }

    /// The tabs of the last run are back before the file that was asked for.
    func testAFileAskedForDuringTheReturnComesInFront() async throws {
        let (first, _, _, _) = try await twoSessions()
        let d = try app.file("d.md", "Fourth")
        app.disk.holdNextLoad(of: d)
        app.disk.holdNextLoad(of: app.url("a.md"))
        let window = try app.returnWindow(first)
        try await app.wait("the window reads its files") { window.returningSession != nil }
        app.command(.openHiMarkdownFileURL, in: window, object: d)
        app.disk.letGo(app.url("a.md"))
        try await app.wait("the tab is back") { window.names == ["a.md"] }
        app.disk.letGo(d)
        try await app.wait("the file is open") { window.names == ["a.md", "d.md"] }
        XCTAssertEqual(window.active?.displayName, "d.md")
    }

    func testARecoveryDraftRespectsAnExplicitReturnToTheRestoredTab() async throws {
        let (_, id, _, _) = try await twoSessions()
        var recovered = MarkdownDocument.empty
        recovered.text = "Last night's unsaved work"
        try app.recovery.storeRecoveryDraft(for: recovered)
        let other = try app.file("other.md", "Third")
        app.disk.holdNextLoad(of: other)
        defer { app.disk.letGo(other) }
        PendingExternalOpenURLs.shared.enqueue([other])
        let window = try app.returnWindow(id)
        try await app.wait("both tabs are back") { window.names == ["b.md", "c.md"] }
        app.command(.switchToPreviousHiMarkdownTab, in: window)
        XCTAssertEqual(window.active?.displayName, "b.md")
        app.command(.switchToNextHiMarkdownTab, in: window)
        XCTAssertEqual(window.active?.displayName, "c.md")
        app.disk.letGo(other)

        try await waitForStart(of: [window])
        XCTAssertEqual(window.active?.displayName, "c.md")
        XCTAssertEqual(window.documents.count, 4)
        XCTAssertTrue(window.texts.contains(recovered.text))
    }

    func testAnEditInAReturningTabStillTakesPrecedenceAfterAutosave() async throws {
        let (id, _, a, _) = try await twoSessions()
        var recovered = MarkdownDocument.empty
        recovered.text = "Last night's unsaved work"
        try app.recovery.storeRecoveryDraft(for: recovered)

        let other = try app.file("other.md", "Third")
        app.disk.holdNextLoad(of: other)
        defer { app.disk.letGo(other) }
        PendingExternalOpenURLs.shared.enqueue([other])
        let window = try app.returnWindow(id)
        try await app.wait("the restored file is editable") { window.positions.editor?.textView.string == "First" }
        try app.type(" continued", in: window)
        try await app.waitUntilSaved("First continued", at: a, by: window)
        app.disk.letGo(other)

        try await waitForStart(of: [window])
        XCTAssertEqual(window.active?.displayName, "a.md", "the user is still writing here")
        XCTAssertEqual(try app.editor(in: window).string, "First continued")
        XCTAssertEqual(Set(window.texts), ["First continued", "Third", recovered.text])
        XCTAssertEqual(app.text(of: other), "Third")
    }

    func testNoDraftToRecoverDoesNotFinishPinyinInTheReturnedTab() async throws {
        let (id, _, a, _) = try await twoSessions()
        let other = try app.file("other.md", "Third")
        app.disk.holdNextLoad(of: other)
        defer { app.disk.letGo(other) }
        PendingExternalOpenURLs.shared.enqueue([other])
        let window = try app.returnWindow(id)
        try await app.wait("the restored file is editable") { window.positions.editor?.textView.string == "First" }
        try app.compose("ni", in: window)
        app.disk.letGo(other)

        try await waitForStart(of: [window])
        XCTAssertEqual(window.names, ["a.md", "other.md"])
        XCTAssertEqual(window.active?.displayName, "a.md")
        let editor = try app.editor(in: window)
        guard editor.hasMarkedText() else { return XCTFail("Opening the window committed unfinished input") }
        XCTAssertEqual(editor.string, "Firstni")
        XCTAssertEqual(app.text(of: a), "First")
        editor.insertText("你", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await app.waitUntilSaved("First你", at: a, by: window)
    }

    func testTabsOnADiskThatIsNotConnectedWaitForTheNextLaunch() async throws {
        let b = try app.file("b.md", "Second")
        let id = try await app.open(.files([b]), showing: ["b.md"]).id
        app.windows.finishSessions()
        let away = "/Volumes/Hi Markdown Tests \(UUID().uuidString)"
        let missing = WindowSession.Tab(path: away + "/a.md", position: nil)
        let session = WindowSession(
            tabs: [missing, .init(path: b.path, position: nil), .init(path: app.url("gone.md").path, position: nil)],
            activeTab: 0, folderPath: away + "/Notes"
        )
        let store = WindowSessionStore(file: app.sessionFile)
        _ = store.claim(id)
        store.finish([id: session])

        for _ in 1...2 {
            app.relaunch()
            let returned = try app.returnWindow(id)
            try await waitForStart(of: [returned])
            XCTAssertEqual(returned.names, ["b.md"])
            app.windows.finishSessions()
            let kept = try XCTUnwrap(WindowSessionStore(file: app.sessionFile).claim(id))
            XCTAssertEqual(Set(kept.tabs.map(\.path)), [b.path, missing.path], "a deleted file does not come back")
            XCTAssertEqual(kept.folderPath, away + "/Notes")
        }
        XCTAssertEqual(app.reports, [])
    }

    func testUnsavedTextOfTwoWindowsReturnsOnceAfterACrash() async throws {
        let a = try app.file("a.md", "First"), b = try app.file("b.md", "Second")
        let first = try await app.open(.files([a]), showing: ["a.md"])
        let second = try await app.open(.files([b]), showing: ["b.md"])
        let ids = [first.id, second.id]
        var drafts = [first.documents[0], second.documents[0]]
        drafts[0].text = "First, unsaved"
        drafts[1].text = "Second, unsaved"
        app.windows.finishSessions()
        app.relaunch()
        for draft in drafts { try app.recovery.storeRecoveryDraft(for: draft) }

        let returned = try ids.map { try app.returnWindow($0) }
        try await waitForStart(of: returned)
        XCTAssertEqual(
            returned.flatMap(\.texts).sorted(), ["First", "First, unsaved", "Second", "Second, unsaved"]
        )
        XCTAssertEqual(app.text(of: a), "First")
        XCTAssertEqual(app.text(of: b), "Second")
    }

    private func waitForStart(of windows: [DocumentWindow]) async throws {
        try await app.wait("the start is over") {
            windows
                .allSatisfy { $0.returningSession == nil && !($0.active?.fileURL == nil && $0.names == ["Untitled.md"])
                }
        }
    }

    /// The sessions of two windows, before either has returned: a, and b with c.
    private func twoSessions() async throws -> (UUID, UUID, a: URL, b: URL) {
        let a = try app.file("a.md", "First"), b = try app.file("b.md", "Second"), c = try app.file("c.md", "Third")
        let first = try await app.open(.files([a]), showing: ["a.md"])
        let second = try await app.open(.files([b, c]), showing: ["b.md", "c.md"])
        app.windows.finishSessions()
        app.relaunch()
        return (first.id, second.id, a, b)
    }
}
