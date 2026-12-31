import AppKit
import XCTest
@testable import HiMarkdown

final class MultipleWindowDocumentTests: HiddenWindowsTestCase {
    func testAFileThatIsOpenInAnotherWindowIsShownThere() async throws {
        let file = try app.file("Plan.md", "The plan")
        let first = try await app.open(.files([file]), showing: ["Plan.md"])
        let second = try await app.open(.files([file]), showing: ["Untitled.md"])
        try await app.wait("the first window comes forward") { self.app.broughtForward.last === first.host?.window }
        XCTAssertTrue(second.actions?.workspace().isLoneEmptyDefault == true)
        XCTAssertEqual(app.windows.windows.flatMap(\.documents).filter { $0.fileURL != nil }.count, 1)
    }

    func testFolderSearchFollowsTheDraftInTheWindowThatOwnsTheFile() async throws {
        let a = try app.file("A.md", "Working ")
        let b = try app.file("B.md", "Second window")
        let first = try await app.open(.files([a]), showing: ["A.md"])
        let other = try await app.open(.files([b]), showing: ["B.md"])
        try app.type("draft", in: first)
        let input = WorkspaceSearchInput(
            accessURL: app.directory, files: [a, b], openTexts: app.windows.openTextsForSearch()
        )
        let hit = try XCTUnwrap(WorkspaceSearch.search(query: "draft", input: input).first?.matches.first)
        let owner = try XCTUnwrap(app.windows.owner(of: hit.fileURL))
        app.windows.show(owner.session, in: owner.window, destination: .search(hit))
        try await app.wait("the open draft shows the match") {
            try self.app.editor(in: first).selectedRange() == hit.documentRange
        }
        XCTAssertEqual(app.broughtForward.last, first.window)
        XCTAssertEqual(first.texts, ["Working draft"])
        XCTAssertEqual(other.texts, ["Second window"])
        XCTAssertEqual(try app.editor(in: other).selectedRange().length, 0)
    }

    func testEachWindowSavesOnlyItsOwnText() async throws {
        let a = try app.file("a.md", "First")
        let b = try app.file("b.md", "Second")
        let first = try await app.open(.files([a]), showing: ["a.md"])
        let second = try await app.open(.files([b]), showing: ["b.md"])
        try app.type(" one", in: first)
        try app.type(" two", in: second)
        try app.type(" more", in: first)
        try await app.wait("both files are saved") {
            app.text(of: a) == "First one more" && app.text(of: b) == "Second two"
        }
        XCTAssertEqual(first.documents.map(\.text), ["First one more"])
        XCTAssertEqual(second.documents.map(\.text), ["Second two"])
    }

    func testADocumentMovesToANewWindowWithItsUnsavedText() async throws {
        let a = try app.file("a.md", "First")
        let b = try app.file("b.md", "Second")
        let source = try await app.open(.files([a, b]), showing: ["a.md", "b.md"])
        try app.type(" unsaved", in: source)
        let id = try XCTUnwrap(source.documents.last?.sessionID)

        let target = try await app.open(.document(id), showing: ["b.md"])
        XCTAssertEqual(target.documents.map(\.text), ["Second unsaved"])
        XCTAssertEqual(target.documents.map(\.sessionID), [id])
        XCTAssertEqual(source.documents.map(\.displayName), ["a.md"])
        XCTAssertEqual(try app.editor(in: target).selectedRange().location, "Second unsaved".utf16.count)

        try app.type(" text", in: target)
        try app.type(" kept", in: source)
        try await app.wait("each file has its own text") {
            app.text(of: b) == "Second unsaved text" && app.text(of: a) == "First kept"
        }
        try await app.waitForDebounce()
        XCTAssertEqual(app.text(of: b), "Second unsaved text", "the old window writes nothing any more")
    }

    func testAChangeByAnotherAppReachesOnlyTheWindowThatHasTheFile() async throws {
        let a = try app.file("a.md", "First")
        let b = try app.file("b.md", "Second")
        let first = try await app.open(.files([a]), showing: ["a.md"])
        let second = try await app.open(.files([b]), showing: ["b.md"])
        try app.type(" mine", in: second)
        try await app.wait("the second file is saved") { app.text(of: b) == "Second mine" }

        try "First, changed elsewhere".write(to: a, atomically: true, encoding: .utf8)
        try await app.wait("the first window shows the new text") {
            first.documents.map(\.text) == ["First, changed elsewhere"]
        }
        XCTAssertEqual(second.documents.map(\.text), ["Second mine"])
        try app.type(" too", in: second)
        try await app.wait("the second window goes on saving") { app.text(of: b) == "Second mine too" }
        XCTAssertEqual(app.text(of: a), "First, changed elsewhere")
    }

    func testAClosedWindowLeavesItsFileToOthers() async throws {
        let file = try app.file("Plan.md", "The plan")
        let first = try await app.open(.files([file]), showing: ["Plan.md"])
        first.window?.close()
        XCTAssertNil(app.windows.owner(of: file))
        let second = try await app.open(.files([file]), showing: ["Plan.md"])
        XCTAssertTrue(app.windows.owner(of: file)?.window === second)
    }

    func testARenamedFolderIsFollowedInEveryWindow() async throws {
        let a = try app.file("notes/a.md", "First")
        let b = try app.file("notes/sub/b.md", "Second")
        let first = try await app.open(.files([a]), showing: ["a.md"])
        let second = try await app.open(.files([b]), showing: ["b.md"])
        try app.type(" edited", in: first)
        try app.type(" edited", in: second)

        let old = app.url("notes"), new = app.url("archive")
        app.rename(old, to: "archive")
        let movedA = new.appendingPathComponent("a.md"), movedB = new.appendingPathComponent("sub/b.md")
        try await app.wait("both windows save to the new place") {
            app.text(of: movedA) == "First edited" && app.text(of: movedB) == "Second edited"
        }
        XCTAssertFalse(app.exists(old), "nothing is written to the old place")
    }

    func testAllWindowsReturnWithTabsCaretAndUnsavedDraft() async throws {
        let long = (1...80).map { "Paragraph \($0)." }.joined(separator: "\n\n")
        let a = try app.file("a.md", long)
        let b = try app.file("b.md", "Second")
        let c = try app.file("c.md", "Third")
        let gone = try app.file("gone.md", "Gone")
        let first = try await app.open(.files([a, b, gone]), showing: ["a.md", "b.md", "gone.md"])
        first.actions?.show(first.documents[0].sessionID, nil)
        let second = try await app.open(.files([c]), showing: ["c.md"])
        try await app.wait("the first tab is in the editor") { try app.editor(in: first).string == long }
        let caret = (long as NSString).range(of: "Paragraph 41.")
        let editor = try app.editor(in: first)
        editor.setSelectedRange(caret)
        editor.scrollRangeToVisible(caret)
        let scrolled = try XCTUnwrap(editor.enclosingScrollView).contentView.bounds.minY
        XCTAssertGreaterThan(scrolled, 100)
        let ids = [first.id, second.id]

        app.windows.finishSessions()
        try FileManager.default.removeItem(at: gone)
        app.relaunch()

        let returned = try ids.map { try app.returnWindow($0) }
        try await app.wait("both windows have their tabs") {
            returned.map { $0.documents.map(\.displayName) } == [["a.md", "b.md"], ["c.md"]]
        }
        try await app.wait("the place is restored") {
            let editor = try app.editor(in: returned[0])
            let y = editor.enclosingScrollView?.contentView.bounds.minY ?? 0
            return editor.selectedRange() == caret && abs(y - scrolled) < 4
        }
        XCTAssertEqual(returned[0].actions?.workspace().activeIndex, 0)
    }

    func testQuittingBeforeAWindowHasReturnedKeepsItsTabs() async throws {
        let a = try app.file("a.md", "First")
        let first = try await app.open(.files([a]), showing: ["a.md"])
        app.windows.finishSessions()
        let id = first.id
        app.relaunch()
        app.disk.holdNextLoad(of: a)
        let window = try app.returnWindow(id)
        try await app.wait("the window has begun to read its files") { window.returningSession != nil }
        app.windows.finishSessions()

        app.relaunch()
        app.disk.letGo(a)
        let returned = try app.returnWindow(id)
        try await app.wait("the tabs are still there") { returned.documents.map(\.displayName) == ["a.md"] }
    }

    func testTextRecoveredAfterACrashComesFirstBesideTheReturnedTabs() async throws {
        let a = try app.file("a.md", "First")
        let window = try await app.open(.files([a]), showing: ["a.md"])
        app.windows.finishSessions()
        var draft = window.documents[0]
        draft.text = "First and more"
        let id = window.id
        app.relaunch()
        try app.recovery.storeRecoveryDraft(for: draft)

        let returned = try app.returnWindow(id)
        try await app.wait("file and draft are open") {
            returned.documents.map(\.displayName) == ["a.md", "Recovered a.md"]
        }
        let workspace = try XCTUnwrap(returned.actions?.workspace())
        XCTAssertEqual(workspace.activeDocument.text, "First and more")
        XCTAssertNil(workspace.activeDocument.fileURL, "it must not replace the file by itself")
        XCTAssertEqual(app.text(of: a), "First")
    }
}
