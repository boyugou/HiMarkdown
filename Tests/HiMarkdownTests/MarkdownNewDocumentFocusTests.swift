import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownNewDocumentFocusTests: XCTestCase {
    func testNewDocumentReceivesFirstInputAfterAnAuxiliaryFieldHadFocus() async throws {
        var outgoing = "# Earlier note"
        let firstSession = UUID()
        let hosting = NSHostingView(rootView: MarkdownEditorView(
            text: Binding(get: { outgoing }, set: { outgoing = $0 }),
            documentSessionID: firstSession, openDocumentSessionIDs: [firstSession]
        ))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 500),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        let root = try XCTUnwrap(window.contentView)
        hosting.frame = NSRect(x: 0, y: 0, width: 700, height: 460)
        root.addSubview(hosting)
        let outlineFilter = NSSearchField(frame: NSRect(x: 10, y: 470, width: 240, height: 22))
        root.addSubview(outlineFilter)
        window.layoutIfNeeded()
        let editor = try XCTUnwrap(editor(in: hosting))
        XCTAssertEqual(editor.installedDocumentSessionID, firstSession)
        XCTAssertEqual(editor.textView.string, outgoing)
        XCTAssertTrue(window.makeFirstResponder(outlineFilter))
        let filterInput = try XCTUnwrap(outlineFilter.currentEditor() as? NSTextView)
        XCTAssertTrue(window.firstResponder === filterInput)

        var newText = ""
        let newSession = UUID()
        let request = MarkdownNewDocumentFocusRequest(sessionID: newSession) { newSession }
        let incomingEditor = MarkdownEditorView(
            text: Binding(get: { newText }, set: { newText = $0 }),
            documentSessionID: newSession,
            newDocumentFocusRequest: request, openDocumentSessionIDs: [firstSession, newSession]
        )
        hosting.rootView = incomingEditor
        window.layoutIfNeeded()
        await nextMainTurn()
        XCTAssertEqual(editor.installedDocumentSessionID, newSession)
        XCTAssertEqual(editor.textView.string, "")
        let responder = try XCTUnwrap(window.firstResponder as? NSTextView)
        XCTAssertTrue(responder === editor.textView)
        responder.insertText("H", replacementRange: responder.selectedRange())
        XCTAssertEqual(newText, "H")
        XCTAssertEqual(outgoing, "# Earlier note")
        XCTAssertEqual(filterInput.string, "")

        XCTAssertTrue(window.makeFirstResponder(outlineFilter))
        hosting.rootView = incomingEditor
        window.layoutIfNeeded()
        await nextMainTurn()
        XCTAssertTrue(window.firstResponder === outlineFilter.currentEditor())
    }

    func testFocusWaitsForTheNewEditorToJoinItsWindow() async throws {
        let editor = MarkdownTextViewContainer()
        let session = UUID()
        let request = MarkdownNewDocumentFocusRequest(sessionID: session) { session }
        editor.installDocumentSession(session)
        editor.updateNewDocumentFocusRequest(request)
        await nextMainTurn()
        XCTAssertTrue(request.isPending)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = editor
        await nextMainTurn()
        XCTAssertTrue(window.firstResponder === editor.textView)
        XCTAssertFalse(request.isPending)
    }

    func testPendingRequestDoesNotStealFocusAfterAnotherTabIsInstalled() async throws {
        let host = makeBlockedFocusEditor()
        XCTAssertTrue(host.window.makeFirstResponder(host.filter))
        let focusedFilter = try XCTUnwrap(host.filter.currentEditor())
        let targetSession = UUID()
        host.container.installDocumentSession(targetSession)
        host.container
            .updateNewDocumentFocusRequest(MarkdownNewDocumentFocusRequest(sessionID: targetSession) { targetSession })

        await nextMainTurn()
        host.container.installDocumentSession(UUID())
        resumeFocus(in: host.window)
        await nextMainTurn()

        XCTAssertTrue(host.window.firstResponder === focusedFilter)
    }

    func testAWorkspaceTabSwitchInvalidatesFocusBeforeAppKitUpdates() async {
        let host = makeBlockedFocusEditor()
        XCTAssertTrue(host.window.makeFirstResponder(host.filter))
        let target = UUID()
        var activeSession = target
        let request = MarkdownNewDocumentFocusRequest(sessionID: target) { activeSession }
        host.container.installDocumentSession(target)
        host.container.updateNewDocumentFocusRequest(request)

        await nextMainTurn()
        activeSession = UUID()
        resumeFocus(in: host.window)
        await nextMainTurn()

        XCTAssertEqual(host.container.installedDocumentSessionID, target)
        XCTAssertTrue(host.window.firstResponder === host.filter.currentEditor())
        XCTAssertFalse(request.isPending)
    }

    func testRejectedHandoffResumesWhenItsWindowBecomesAvailable() async {
        let host = makeBlockedFocusEditor()
        XCTAssertTrue(host.window.makeFirstResponder(host.filter))
        let target = UUID()
        let request = MarkdownNewDocumentFocusRequest(sessionID: target) { target }
        host.container.installDocumentSession(target)
        host.container.updateNewDocumentFocusRequest(request)
        await nextMainTurn()
        XCTAssertTrue(request.isPending)
        XCTAssertFalse(host.window.firstResponder === host.container.textView)

        resumeFocus(in: host.window)
        await nextMainTurn()

        XCTAssertTrue(host.window.firstResponder === host.container.textView)
        XCTAssertFalse(request.isPending)
    }

    func testPendingRequestRespectsAnotherControlChosenBeforeRetry() async {
        let host = makeBlockedFocusEditor()
        let secondFilter = NSSearchField(frame: NSRect(x: 175, y: 0, width: 160, height: 22))
        host.container.addSubview(secondFilter)
        XCTAssertTrue(host.window.makeFirstResponder(host.filter))
        let target = UUID()
        let request = MarkdownNewDocumentFocusRequest(sessionID: target) { target }
        host.container.installDocumentSession(target)
        host.container.updateNewDocumentFocusRequest(request)

        await nextMainTurn()
        XCTAssertTrue(host.window.makeFirstResponder(secondFilter))
        resumeFocus(in: host.window)
        await nextMainTurn()

        XCTAssertTrue(host.window.firstResponder === secondFilter.currentEditor())
        XCTAssertFalse(request.isPending)
    }

    private func makeBlockedFocusEditor() -> (
        window: FocusHandoffWindow, container: MarkdownTextViewContainer, filter: NSSearchField
    ) {
        let window = FocusHandoffWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let container = MarkdownTextViewContainer()
        window.contentView = container
        let filter = NSSearchField(frame: NSRect(x: 5, y: 0, width: 160, height: 22))
        container.addSubview(filter)
        return (window, container, filter)
    }

    private func resumeFocus(in window: FocusHandoffWindow) {
        window.refusesEditorFocus = false
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    }

    private func editor(in view: NSView) -> MarkdownTextViewContainer? {
        if let editor = view as? MarkdownTextViewContainer { return editor }
        return view.subviews.lazy.compactMap { self.editor(in: $0) }.first
    }

    private func nextMainTurn() async {
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }
}

private final class FocusHandoffWindow: NSWindow {
    var refusesEditorFocus = true

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        // Report success without installing the intended responder, as can
        // happen when AppKit falls back to the window itself.
        if refusesEditorFocus, responder is MarkdownTextView { return true }
        return super.makeFirstResponder(responder)
    }
}
