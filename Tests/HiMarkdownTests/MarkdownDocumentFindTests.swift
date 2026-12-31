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
    func testUndoReplaceAllReturnsToTheWritingCaretBeforeTyping() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let view = container.textView
        let source = """
        # Field Survey

        First cedar in the paragraph.

        | Marker | State |
        | --- | --- |
        | cedar | saved |

        Last `cedar` in the paragraph.
        """
        var text = source
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { text }, set: { text = $0 }))
        view.delegate = coordinator
        container.installDocumentSession(UUID())
        container.updateText(source)
        editor.window.contentView?.layoutSubtreeIfNeeded()
        let caret = NSRange(location: source.utf16.count, length: 0)

        let restorePasteboard = installFindPasteboard(query: "cedar")
        defer { restorePasteboard() }
        _ = try showReplaceInterface(in: container, query: "cedar")
        view.setSelectedRange(caret)
        perform(.replaceAll, in: view)
        let replaced = source.replacingOccurrences(of: "cedar", with: "")
        XCTAssertEqual(view.string, replaced)

        let undo = try XCTUnwrap(view.undoManager)
        undo.undo()
        XCTAssertEqual(view.string, source)
        XCTAssertEqual(view.selectedRanges.map(\.rangeValue), [caret])
        undo.redo()
        XCTAssertEqual(view.string, replaced)
        XCTAssertEqual(view.selectedRange(), NSRange(location: replaced.utf16.count, length: 0))
        undo.undo()

        view.insertText("x", replacementRange: view.selectedRange())
        XCTAssertEqual(view.string, source + "x")
        XCTAssertEqual(text, source + "x")
    }

    /// The formatted document hides link addresses, so a bulk replacement
    /// there must not rewrite them. Source mode shows and replaces them.
    @MainActor
    func testReplaceAllCoversTheTextOnThePage() throws {
        let source = "Lake levels, **the lake** list, [[Plan-lake|Next lake]] and [forecast](https://example.org/lake).\n\nLast lake."
        let lakes = try NSRegularExpression(pattern: "lake", options: .caseInsensitive)
            .matches(in: source, range: NSRange(location: 0, length: source.utf16.count)).map(\.range)
        XCTAssertEqual(lakes.count, 6)
        for sourceMode in [false, true] {
            let editor = makeMarkdownTextViewFocusedEditor()
            let container = editor.container
            let view = container.textView
            var text = source
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { text }, set: { text = $0 }))
            view.delegate = coordinator
            container.installDocumentSession(UUID())
            container.updateText(source)
            container.sourceCodeMode = sourceMode
            editor.window.contentView?.layoutSubtreeIfNeeded()
            let restorePasteboard = installFindPasteboard(query: "lake")
            defer { restorePasteboard() }
            _ = try showReplaceInterface(in: container, query: "lake")
            let caret = NSRange(location: source.utf16.count, length: 0)

            // The All button of the Find bar, with its empty replacement.
            view.setSelectedRange(caret)
            perform(.replaceAll, in: view)
            let address = sourceMode ? "https://example.org/" : "https://example.org/lake"
            let removed = " levels, **the ** list, [[Plan-\(sourceMode ? "" : "lake")|Next ]] and [forecast](\(address)).\n\nLast ."
            XCTAssertEqual(view.string, removed)
            XCTAssertEqual(text, removed)
            XCTAssertEqual(view.selectedRange(), NSRange(location: removed.utf16.count, length: 0))
            try XCTUnwrap(view.undoManager).undo()
            XCTAssertEqual(text, source)
            XCTAssertEqual(view.selectedRange(), caret)

            // AppKit asks before replacing. A refusal means the editor has
            // already replaced the visible matches itself.
            let accepted = view.shouldReplaceCharacters(
                inRanges: lakes.map { NSValue(range: $0) }, with: lakes.map { _ in "bay" }
            )
            XCTAssertEqual(accepted, sourceMode)
            if !sourceMode {
                let replaced = "bay levels, **the bay** list, [[Plan-lake|Next bay]] and [forecast](https://example.org/lake).\n\nLast bay."
                XCTAssertEqual(text, replaced)
                XCTAssertEqual(view.selectedRange(), NSRange(location: replaced.utf16.count, length: 0))
            }
        }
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
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0))
        perform(.replace, in: textView)
        XCTAssertEqual(textView.string, source)

        perform(.nextMatch, in: textView)
        XCTAssertEqual((source as NSString).substring(with: textView.selectedRange()), "amber")
        perform(.replace, in: textView)
        XCTAssertEqual(textView.string, "first , second amber.")
    }

    @MainActor
    func testSingleReplaceLeavesAnUnrelatedSelectionIntact() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let textView = container.textView
        let source = "This lilac marker occurs before AMBER."
        container.updateText(source)

        let restorePasteboard = installFindPasteboard(query: "amber")
        defer { restorePasteboard() }
        _ = try showReplaceInterface(in: container, query: "amber")

        textView.setSelectedRange((source as NSString).range(of: "lilac"))
        perform(.replace, in: textView)
        XCTAssertEqual(textView.string, source)
        XCTAssertFalse(textView.undoManager?.canUndo ?? true)

        perform(.nextMatch, in: textView)
        XCTAssertEqual((source as NSString).substring(with: textView.selectedRange()), "AMBER")
        perform(.replace, in: textView)
        XCTAssertEqual(textView.string, "This lilac marker occurs before .")
    }

    @MainActor
    func testSingleReplaceRespectsCaseSensitiveFind() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        let textView = container.textView
        let source = "An AMBER marker and an amber marker."
        container.updateText(source)

        let restorePasteboard = installFindPasteboard(query: "amber", caseInsensitive: false)
        defer { restorePasteboard() }
        _ = try showReplaceInterface(in: container, query: "amber")

        textView.setSelectedRange((source as NSString).range(of: "AMBER"))
        perform(.replace, in: textView)
        XCTAssertEqual(textView.string, source)

        perform(.nextMatch, in: textView)
        XCTAssertEqual((source as NSString).substring(with: textView.selectedRange()), "amber")
        perform(.replace, in: textView)
        XCTAssertEqual(textView.string, "An AMBER marker and an  marker.")
    }

    @MainActor
    func testSingleReplaceRespectsTheNativeWordMatchingMode() throws {
        let source = "chamber amber ambergris"
        let occurrences = source as NSString
        let first = occurrences.range(of: "amber")
        let middleWord = occurrences.range(of: " amber ")
        let second = NSRange(location: middleWord.location + 1, length: first.length)
        let third = occurrences.range(of: "amber", options: .backwards)
        let cases: [(NSTextFinder.MatchingType, [NSRange], NSRange)] = [
            (.fullWord, [first, third], second),
            (.startsWith, [first], third)
        ]
        for (mode, nonMatches, match) in cases {
            let editor = makeMarkdownTextViewFocusedEditor()
            let container = editor.container
            let textView = container.textView
            container.updateText(source)
            let restorePasteboard = installFindPasteboard(query: "amber", matchingType: mode)
            defer { restorePasteboard() }
            _ = try showReplaceInterface(in: container, query: "amber")

            for range in nonMatches {
                textView.setSelectedRange(range)
                perform(.replace, in: textView)
                XCTAssertEqual(textView.string, source, "\(mode) should leave \(range) intact")
            }

            textView.setSelectedRange(NSRange(location: match.location, length: 0))
            perform(.nextMatch, in: textView)
            XCTAssertEqual(textView.selectedRange(), match)
            perform(.replace, in: textView)
            XCTAssertEqual(textView.string, occurrences.replacingCharacters(in: match, with: ""))
        }
    }

    @MainActor
    func testReplacementAuthorizationRespectsTheSuffixSearchOption() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        let source = "chamber and ambergris"
        editor.container.updateText(source)
        let restorePasteboard = installFindPasteboard(query: "amber", matchingType: .endsWith)
        defer { restorePasteboard() }

        let prefix = (source as NSString).range(of: "amber", options: .backwards)
        XCTAssertFalse(textView.shouldReplaceCharacters(inRanges: [NSValue(range: prefix)], with: [""]))
        let suffix = (source as NSString).range(of: "amber")
        XCTAssertTrue(textView.shouldReplaceCharacters(inRanges: [NSValue(range: suffix)], with: [""]))
    }

    @MainActor
    func testFindBarDoesNotAuthorizeAQueryFromAnotherEditor() throws {
        let editor = makeMarkdownTextViewFocusedEditor()
        let textView = editor.container.textView
        let source = "This lilac marker occurs before amber."
        editor.container.updateText(source)
        let restorePasteboard = installFindPasteboard(query: "amber")
        defer { restorePasteboard() }
        _ = try showReplaceInterface(in: editor.container, query: "amber")

        let restoreQuery = installFindPasteboard(query: "lilac")
        defer { restoreQuery() }
        let staleRange = (source as NSString).range(of: "lilac")
        XCTAssertFalse(textView.shouldReplaceCharacters(inRanges: [NSValue(range: staleRange)], with: ["violet"]))
        XCTAssertEqual(textView.string, source)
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
    private func installFindPasteboard(
        query: String,
        caseInsensitive: Bool = true,
        matchingType: NSTextFinder.MatchingType = .contains
    ) -> () -> Void {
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
            FindOption.textFinderCaseInsensitiveKey.rawValue: caseInsensitive,
            FindOption.textFinderMatchingTypeKey.rawValue: matchingType.rawValue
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
