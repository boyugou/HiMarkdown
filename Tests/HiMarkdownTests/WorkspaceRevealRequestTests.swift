import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class WorkspaceRevealRequestTests: XCTestCase {
    private let file = URL(fileURLWithPath: "/workspace/Field notes.md")
    private let original = "Date: Friday\nRoute: headland\nTime: 08:30"

    private func match(_ word: String) throws -> WorkspaceSearchMatch {
        try XCTUnwrap(WorkspaceSearch.search(query: word, in: [(file, original)]).first?.matches.first)
    }

    func testOnlyTheRequestedTabCanConsumeTheRequestAndOnlyOnce() throws {
        let a = UUID(), b = UUID()
        let first = try WorkspaceDestination.search(match("Friday"))
        let second = try WorkspaceDestination.search(match("headland"))
        let request = WorkspaceRevealRequest(sessionID: a, destination: first)
        let other = WorkspaceRevealRequest(sessionID: b, destination: second)
        XCTAssertNil(request.take(for: nil))
        XCTAssertNil(request.take(for: b))
        XCTAssertEqual(request.take(for: a), first)
        XCTAssertNil(request.take(for: a))
        XCTAssertEqual(other.take(for: b), second)
    }

    func testLatestSearchWinsAndOnlySelectsInsideItsInstalledSession() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let editor = host.container
        let session = UUID()
        let current = "天气 🌧️\n" + original
        editor.installDocumentSession(session)
        editor.updateText(current)
        editor.layoutSubtreeIfNeeded()
        editor.finalizeDeferredWidthTracking()
        let first = try WorkspaceRevealRequest(sessionID: session, destination: .search(match("Friday")))
        let last = try WorkspaceRevealRequest(sessionID: session, destination: .search(match("headland")))
        editor.textView.scheduleTableCellOpen { _ in XCTFail("A previous click took focus back") }
        editor.scheduleWorkspaceReveal(first)
        XCTAssertNil(editor.textView.pendingTableCellOpen)
        editor.scheduleWorkspaceReveal(last)
        XCTAssertFalse(first.isPending(for: session))
        XCTAssertTrue(editor.resolveWorkspaceReveal())
        XCTAssertEqual(editor.textView.selectedRange(), (current as NSString).range(of: "headland"))
        XCTAssertFalse(editor.resolveWorkspaceReveal())

        let older = try WorkspaceRevealRequest(sessionID: session, destination: .search(match("Friday")))
        editor.scheduleWorkspaceReveal(older)
        editor.installDocumentSession(UUID())
        editor.updateText(current)
        let start = NSRange(location: 0, length: 0)
        editor.textView.setSelectedRange(start)
        XCTAssertFalse(editor.resolveWorkspaceReveal())
        XCTAssertEqual(editor.textView.selectedRange(), start)
        XCTAssertFalse(older.isPending(for: session))
    }

    func testAReplacedPassageDoesNotSelectUnrelatedTextAtTheOldOffset() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let editor = host.container
        let session = UUID()
        editor.installDocumentSession(session)
        editor.updateText("Current note has no matching word.")
        editor.layoutSubtreeIfNeeded()
        editor.finalizeDeferredWidthTracking()
        let start = NSRange(location: 3, length: 0)
        editor.textView.setSelectedRange(start)
        let request = try WorkspaceRevealRequest(sessionID: session, destination: .search(match("headland")))
        editor.scheduleWorkspaceReveal(request)
        XCTAssertFalse(editor.resolveWorkspaceReveal())
        XCTAssertFalse(request.isPending(for: session))
        XCTAssertEqual(editor.textView.selectedRange(), start)
    }

    func testStaleHitCannotReplaceARestoredSelectionByTypingOrPasting() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let editor = host.container, session = UUID()
        let note = "Keep my draft"
        editor.installDocumentSession(session)
        editor.updateText(note)
        editor.layoutSubtreeIfNeeded()
        editor.finalizeDeferredWidthTracking()
        enum Operation: CaseIterable { case key, paste, insertion, deferred }
        for operation in Operation.allCases {
            editor.textView.setSelectedRange(NSRange(location: 0, length: 4))
            let request = try WorkspaceRevealRequest(sessionID: session, destination: .search(match("headland")))
            editor.scheduleWorkspaceReveal(request)
            switch operation {
            case .key:
                try typeX(in: host)
            case .paste:
                let pasteboard = NSPasteboard.withUniqueName()
                defer { pasteboard.releaseGlobally() }
                pasteboard.setString("tidal pools", forType: .string)
                XCTAssertTrue(editor.textView.pasteMarkdown(from: pasteboard))
            case .insertion:
                editor.textView.insertText("海岸", replacementRange: NSRange(location: NSNotFound, length: 0))
            case .deferred:
                XCTAssertFalse(editor.resolveWorkspaceReveal())
            }
            XCTAssertEqual(editor.textView.string, note, String(describing: operation))
            XCTAssertEqual(editor.textView.selectedRange().length, 0, String(describing: operation))
            XCTAssertTrue(request.didMissSearch, String(describing: operation))
            XCTAssertFalse(request.isPending(for: session), String(describing: operation))
        }
        try typeX(in: host)
        XCTAssertEqual(editor.textView.string, "x" + note)
    }

    func testRevealCommitsPendingChineseInputBeforeWaitingForItsLayout() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let editor = host.container, session = UUID()
        var draft = original
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { draft }, set: { draft = $0 }))
        editor.textView.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        editor.installDocumentSession(session)
        editor.updateText(draft)
        editor.layoutSubtreeIfNeeded()
        editor.finalizeDeferredWidthTracking()
        editor.textView.setSelectedRange(NSRange(location: draft.utf16.count, length: 0))
        editor.textView.setMarkedText(
            "出发", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertTrue(editor.textView.hasMarkedText())
        let request = try WorkspaceRevealRequest(sessionID: session, destination: .search(match("headland")))
        editor.scheduleWorkspaceReveal(request)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        XCTAssertFalse(request.isPending(for: session))
        XCTAssertFalse(editor.textView.hasMarkedText())
        XCTAssertEqual(draft, original + "出发")
        XCTAssertEqual(editor.textView.string, draft)
        XCTAssertEqual(editor.textView.selectedRange(), (draft as NSString).range(of: "headland"))
    }

    func testTypingBeforeTheFirstLayoutReplacesTheHitAndUndoRestoresIt() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let editor = host.container
        let session = UUID()
        var source = original
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        editor.textView.delegate = coordinator
        defer { withExtendedLifetime(coordinator) {} }
        editor.installDocumentSession(session)
        editor.updateTextAwaitingFirstLayout(source)
        let request = try WorkspaceRevealRequest(sessionID: session, destination: .search(match("headland")))
        editor.scheduleWorkspaceReveal(request)
        XCTAssertFalse(editor.resolveWorkspaceReveal())
        try typeX(in: host)
        XCTAssertEqual(editor.textView.string, original.replacingOccurrences(of: "headland", with: "x"))
        XCTAssertFalse(request.isPending(for: session))
        editor.textView.undoManager?.undo()
        XCTAssertEqual(editor.textView.string, original)
    }

    private func typeX(in host: MarkdownTextViewFocusedEditor) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: host.window.windowNumber, context: nil,
            characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7
        ))
        host.container.textView.keyDown(with: event)
    }
}
