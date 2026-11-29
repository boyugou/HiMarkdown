import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownLinkPasteTests: XCTestCase {
    @MainActor
    func testPastingURLOverSelectionCreatesMarkdownLink() {
        let container = MarkdownTextViewContainer()
        container.updateText("Read docs today")
        container.textView.setSelectedRange(NSRange(location: 5, length: 4))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("https://example.com/docs", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Read [docs](https://example.com/docs) today")
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 37, length: 0))
    }

    @MainActor
    func testPastingURLOverSelectionWithBareBracketDeclinesSmartLink() {
        // A selection with a bare `]` can't be a valid link label (it closes the
        // `[` early and leaks the URL as text), so the smart-link declines and the
        // URL pastes as plain text instead of a broken `[a]b](url)`.
        let container = MarkdownTextViewContainer()
        container.updateText("see a]b here")
        container.textView.setSelectedRange((container.textView.string as NSString).range(of: "a]b"))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("https://x.com", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "see https://x.com here")
    }

    @MainActor
    func testPastingURLOverMultiLineSelectionDeclinesSmartLink() {
        // A link label is inline; a multi-line selection can't be valid link text,
        // so the URL pastes as plain text rather than a broken cross-line link.
        let container = MarkdownTextViewContainer()
        container.updateText("alpha\nbeta")
        container.textView.setSelectedRange(NSRange(location: 0, length: 10))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("https://x.com", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "https://x.com")
    }

    @MainActor
    func testPastingURLOverMultipleSelectionsCreatesMarkdownLinks() {
        let container = MarkdownTextViewContainer()
        let source = "Read docs and guide today"
        container.updateText(source)
        container.textView.selectedRanges = [
            NSValue(range: (source as NSString).range(of: "docs")),
            NSValue(range: (source as NSString).range(of: "guide"))
        ]

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("https://example.com/reference", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(
            container.textView.string,
            "Read [docs](https://example.com/reference) and [guide](https://example.com/reference) today"
        )
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 85, length: 0))
    }

    @MainActor
    func testPastingURLOverMixedSelectionsIgnoresInsertionPointsForLinkLabels() {
        let container = MarkdownTextViewContainer()
        let source = "Read docs and guide today"
        container.updateText(source)
        container.textView.selectedRanges = [
            NSValue(range: NSRange(location: 0, length: 0)),
            NSValue(range: (source as NSString).range(of: "docs")),
            NSValue(range: (source as NSString).range(of: "guide"))
        ]

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("https://example.com/reference", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(
            container.textView.string,
            "Read [docs](https://example.com/reference) and [guide](https://example.com/reference) today"
        )
        XCTAssertEqual(container.textView.selectedRange(), NSRange(location: 85, length: 0))
    }

    @MainActor
    func testPastingURLWithParenthesesOverSelectionCreatesStableMarkdownLink() {
        let container = MarkdownTextViewContainer()
        container.updateText("Read API today")
        container.textView.setSelectedRange(NSRange(location: 5, length: 3))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("https://example.com/function(arg)", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Read [API](<https://example.com/function(arg)>) today")
    }

    @MainActor
    func testPastingURLOverSelectionParticipatesInUndoRedo() {
        let editor = makeFocusedEditor()
        let container = editor.container

        container.updateText("Read docs today")
        container.textView.setSelectedRange(NSRange(location: 5, length: 4))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("https://example.com/docs", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Read [docs](https://example.com/docs) today")

        container.textView.undoManager?.undo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Read docs today")

        container.textView.undoManager?.redo()
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.textView.string, "Read [docs](https://example.com/docs) today")
    }

    @MainActor
    func testPastingNonURLOverSelectionKeepsNativePasteBehavior() {
        let container = MarkdownTextViewContainer()
        container.updateText("Read docs today")
        container.textView.setSelectedRange(NSRange(location: 5, length: 4))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("notes", forType: .string)
        container.textView.paste(nil)

        XCTAssertEqual(container.textView.string, "Read notes today")
    }

    @MainActor
    func testLinkCommandUsesClipboardURLForSelectedText() {
        let editor = makeFocusedEditor()
        let container = editor.container

        container.updateText("Read docs today")
        container.textView.setSelectedRange(NSRange(location: 5, length: 4))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("https://example.com/docs", forType: .string)
        NotificationCenter.default.post(name: .applyHiMarkdownLink, object: nil)

        XCTAssertEqual(container.textView.string, "Read [docs](https://example.com/docs) today")
    }

    @MainActor
    func testLinkCommandFallsBackToEmptyDestinationWhenClipboardIsNotURL() {
        let editor = makeFocusedEditor()
        let container = editor.container

        container.updateText("Read docs today")
        container.textView.setSelectedRange(NSRange(location: 5, length: 4))

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString("not a url", forType: .string)
        NotificationCenter.default.post(name: .applyHiMarkdownLink, object: nil)

        XCTAssertEqual(container.textView.string, "Read [docs]() today")
    }

    @MainActor
    private func makeFocusedEditor() -> FocusedEditor {
        let container = MarkdownTextViewContainer()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = container
        window.makeFirstResponder(container.textView)
        return FocusedEditor(container: container, window: window)
    }
}

private struct FocusedEditor {
    let container: MarkdownTextViewContainer
    let window: NSWindow
}
