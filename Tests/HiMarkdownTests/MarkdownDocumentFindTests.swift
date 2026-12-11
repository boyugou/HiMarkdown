import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown

final class MarkdownDocumentFindTests: XCTestCase {
    @MainActor
    func testReplaceAllUsesOnlyMatchesInTheNewDocument() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let textView = container.textView
        let original = "alpha amber amber tail"
        var text = original
        var writes: [String] = []
        let coordinator = MarkdownEditorCoordinator(text: Binding(
            get: { text },
            set: {
                text = $0
                writes.append($0)
            }
        ))
        textView.delegate = coordinator
        container.installDocumentSession(UUID())
        container.updateTextDeferringRender(original)
        editor.window.contentView?.layoutSubtreeIfNeeded()

        let restorePasteboard = installFindPasteboard(query: "amber")
        defer { restorePasteboard() }
        let query = try showReplaceInterface(in: container, query: "amber")
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        perform(.nextMatch, in: textView)
        XCTAssertEqual(textView.selectedRange(), (original as NSString).range(of: "amber"))

        let destination = "cider peach mango plum then amber."
        container.installDocumentSession(UUID())
        text = destination
        container.updateTextDeferringRender(destination)

        XCTAssertTrue(writes.isEmpty, "Installing a document must not write back to its binding")
        XCTAssertTrue(container.scrollView.isFindBarVisible)
        XCTAssertEqual(query.stringValue, "amber")
        perform(.replaceAll, in: textView)
        XCTAssertEqual(textView.string, "cider peach mango plum then .")
        XCTAssertEqual(text, textView.string)
        let undoManager = try XCTUnwrap(textView.undoManager)
        undoManager.undo()
        XCTAssertEqual(textView.string, destination)
        XCTAssertEqual(text, destination)

        // AppKit offers single Replace for an arbitrary selection. Simulate
        // an outgoing match's offsets landing on unrelated words.
        textView.setSelectedRange(NSRange(location: 6, length: 5))
        let noMatch = "pears plums apples oranges"
        container.installDocumentSession(UUID())
        text = noMatch
        container.updateTextDeferringRender(noMatch)
        XCTAssertEqual(textView.selectedRange().length, 0)
        writes.removeAll()
        perform(.replace, in: textView)
        XCTAssertEqual(textView.string, noMatch)
        perform(.replaceAll, in: textView)
        XCTAssertEqual(textView.string, noMatch)
        XCTAssertEqual(text, noMatch)
        XCTAssertTrue(writes.isEmpty)
    }

    @MainActor
    func testIdenticalDocumentDoesNotInheritTheFindSelection() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let textView = container.textView
        let source = "first amber, second amber."
        container.installDocumentSession(UUID())
        container.updateText(source)
        let restorePasteboard = installFindPasteboard(query: "amber")
        defer { restorePasteboard() }
        _ = try showReplaceInterface(in: container, query: "amber")
        let match = (source as NSString).range(of: "amber")
        textView.setSelectedRange(match)
        container.installDocumentSession(UUID())
        container.updateTextDeferringRender(source)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: match.location, length: 0))
        perform(.replace, in: textView)
        XCTAssertEqual(textView.string, source)

        perform(.nextMatch, in: textView)
        XCTAssertEqual((source as NSString).substring(with: textView.selectedRange()), "amber")
        perform(.replace, in: textView)
        XCTAssertEqual(textView.string, "first , second amber.")
    }

    @MainActor
    func testReplaceAllRejectsABatchThatWouldSplitAGrapheme() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let source = "Bold **团队👨‍👩‍👧‍👦** and 👩."
        container.updateText(source)
        editor.window.contentView?.layoutSubtreeIfNeeded()

        let restorePasteboard = installFindPasteboard(query: "👩")
        defer { restorePasteboard() }
        _ = try showReplaceInterface(in: container, query: "👩")

        perform(.replaceAll, in: container.textView)
        XCTAssertEqual(container.textView.string, source)
        XCTAssertFalse(container.textView.undoManager?.canUndo ?? true)
    }

    @MainActor
    func testFullGraphemeCanBeReplacedInTheNativeFindBar() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.updateText("The astronaut 🧑🏽‍🚀.")
        editor.window.contentView?.layoutSubtreeIfNeeded()

        let restorePasteboard = installFindPasteboard(query: "🧑🏽‍🚀")
        defer { restorePasteboard() }
        _ = try showReplaceInterface(in: container, query: "🧑🏽‍🚀")

        perform(.replaceAll, in: container.textView)
        XCTAssertEqual(container.textView.string, "The astronaut .")
    }

    @MainActor
    private func showReplaceInterface(in container: MarkdownTextViewContainer, query: String) throws -> NSSearchField {
        perform(.showReplaceInterface, in: container.textView)
        let bar = try XCTUnwrap(container.scrollView.findBarView)
        let field = try XCTUnwrap(searchField(in: bar))
        field.stringValue = query
        field.sendAction(field.action, to: field.target)
        field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        return field
    }

    @MainActor
    private func installFindPasteboard(query: String) -> () -> Void {
        let pasteboard = NSPasteboard(name: .find)
        let savedItems: [NSPasteboardItem] = pasteboard.pasteboardItems?.map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        } ?? []
        typealias FindOption = NSPasteboard.PasteboardType.TextFinderOptionKey
        let options: [String: Any] = [
            FindOption.textFinderCaseInsensitiveKey.rawValue: true,
            FindOption.textFinderMatchingTypeKey.rawValue: NSTextFinder.MatchingType.contains.rawValue
        ]
        pasteboard.clearContents()
        pasteboard.setString(query, forType: .string)
        pasteboard.setPropertyList(options, forType: .textFinderOptions)
        return {
            pasteboard.clearContents()
            if !savedItems.isEmpty { pasteboard.writeObjects(savedItems) }
        }
    }

    @MainActor
    private func perform(_ action: NSTextFinder.Action, in textView: NSTextView) {
        let sender = NSMenuItem()
        sender.tag = action.rawValue
        textView.performTextFinderAction(sender)
    }

    @MainActor
    private func searchField(in view: NSView) -> NSSearchField? {
        if let field = view as? NSSearchField { return field }
        for subview in view.subviews {
            if let field = searchField(in: subview) { return field }
        }
        return nil
    }
}
