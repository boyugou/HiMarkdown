import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownLivePrefixTypingTests: XCTestCase {
    func testTypingATaskOrLinkWithAutoPairedBrackets() throws {
        overridePreference(EditorPreferences.autoPairDelimitersKey, with: true)
        for input in ["- [x] 今日", "- [ ] Plan", "- [x](url)"] {
            let host = makeMarkdownTextViewFocusedEditor()
            defer { withExtendedLifetime(host) {} }
            let container = host.container
            let view = container.textView
            let storage = try XCTUnwrap(view.textStorage)
            let here = NSRange(location: NSNotFound, length: 0)
            for (index, character) in input.enumerated() {
                view.insertText(String(character), replacementRange: here)
                container.applyMarkdownRendering(preservingSelection: true)
                let visible = storage.length > 2 &&
                    storage.attribute(.hiMarkdownCheckboxGlyph, at: 2, effectiveRange: nil) != nil
                XCTAssertEqual(visible, index >= 5 && !input.contains("("), "\(input) at \(index)")
                XCTAssertEqual(view.selectedRange().location, index + 1, input)
            }
            XCTAssertEqual(view.string, input)
        }
    }

    func testTypingAndErasingContentRestoresTheSameVisiblePrefixOrHeadingPrompt() throws {
        for (prefix, showMarkup) in [
            ("# ", false), ("## ", false), ("###### ", false), ("> ", false), ("> > ", false),
            ("# ", true), ("## ", true), ("###### ", true)
        ] {
            let editor = makeMarkdownTextViewFocusedEditor()
            defer { withExtendedLifetime(editor) {} }
            let container = editor.container
            if showMarkup {
                container.renderSettings = EditorRenderSettings(
                    bodyFontSize: 17, lineHeightMultiple: 1.18, revealsSimpleBlockMarkupOnFocus: true
                )
            }
            let view = container.textView
            var source = ""
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
            view.delegate = coordinator
            let storage = try XCTUnwrap(view.textStorage)

            func checkPrefix() throws {
                container.applyMarkdownRendering(preservingSelection: true)
                let last = storage.length - 1
                guard last >= 0 else { return XCTFail("lost prefix") }
                XCTAssertEqual(view.selectedRange(), NSRange(location: storage.length, length: 0))
                view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))
                let caret = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
                XCTAssertGreaterThan(caret.height, 8, storage.string)
                if !showMarkup, prefix.hasPrefix("#"), storage.string == prefix {
                    // Space commits the heading. Its prompt and the first
                    // letter share an origin, even after clearing the title.
                    let draft = try XCTUnwrap(container.headingDraft(at: storage.length))
                    XCTAssertEqual(draft.level, prefix.count - 1)
                    XCTAssertEqual(draft.marker, NSRange(location: 0, length: storage.length))
                    XCTAssertFalse(draft.placeholder.isEmpty)
                    XCTAssertGreaterThan(draft.font.pointSize, 8)
                    XCTAssertGreaterThan(view.placeholderDrawingColor.alphaComponent, 0.5)
                    return
                }
                XCTAssertNil(container.headingDraft(at: storage.length))
                let font = try XCTUnwrap(storage.attribute(.font, at: last, effectiveRange: nil) as? NSFont)
                XCTAssertGreaterThan(font.pointSize, 5, storage.string)
                XCTAssertNotEqual(
                    storage.attribute(.foregroundColor, at: last, effectiveRange: nil) as? NSColor,
                    .clear
                )
                XCTAssertNil(storage.attribute(.hiMarkdownFrozenBlockMarkup, at: last, effectiveRange: nil))
            }
            for character in prefix {
                view.insertText(String(character), replacementRange: view.selectedRange())
                try checkPrefix()
            }
            view.insertText("字", replacementRange: view.selectedRange())
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertEqual(source, prefix + "字")
            let hidden = storage.attribute(.hiMarkdownFrozenBlockMarkup, at: 0, effectiveRange: nil) != nil
            XCTAssertEqual(hidden, !showMarkup, prefix)
            view.deleteBackward(nil)
            XCTAssertEqual(source, prefix)
            try checkPrefix()
        }
    }

    func testTypingLineLeadingCodeDoesNotAddAnExtraClosingBacktick() {
        for sample in ["`code`", "` 中文 `", "``a`b``", "Use `code`"] {
            let editor = makeMarkdownTextViewFocusedEditor()
            editor.window.orderFront(nil)
            defer { editor.window.orderOut(nil) }
            editor.window.layoutIfNeeded()
            let view = editor.container.textView
            for character in sample {
                view.insertText(String(character), replacementRange: view.selectedRange())
                editor.container.applyMarkdownRendering(preservingSelection: true)
            }
            XCTAssertEqual(view.string, sample)
            XCTAssertEqual(view.selectedRange(), NSRange(location: sample.utf16.count, length: 0))
        }
    }

    func testTypingFromBlankPreservesSourceAndMeasurableInsertionPoint() {
        overridePreference(EditorPreferences.smartPunctuationKey, with: false)
        let ordinary = ["# Title", "##Title", "> quote", "- [ ] task", "**bold**",
                        "_word_", "'word'", "__bold__", "𠀀_name", "~sub~", "^up^", "==mark==", "$x$", "`code`", "---",
                        "[link](url)",
                        "[toc]"]
        var samples = ordinary.map { (input: $0, expected: $0, caret: $0.utf16.count) }
        samples += [
            ("- one\ntwo\n\n", "- one\n- two\n\n", 13),
            ("1. one\ntwo\n\n", "1. one\n2. two\n\n", 15),
            ("```swift\nx\n", "```swift\nx\n\n```", 11)
        ]
        for sample in samples {
            let editor = makeMarkdownTextViewFocusedEditor()
            editor.window.orderFront(nil)
            defer { editor.window.orderOut(nil) }
            editor.window.layoutIfNeeded()
            let view = editor.container.textView
            var source = ""
            let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
            view.delegate = coordinator
            for character in sample.input {
                if character.isNewline {
                    view.insertNewline(nil)
                } else {
                    view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
                }
                editor.container.applyMarkdownRendering(preservingSelection: true)
                let rect = view.firstRect(forCharacterRange: view.selectedRange(), actualRange: nil)
                XCTAssertGreaterThan(rect.height, 8, "Collapsed caret while typing \(source.debugDescription)")
            }
            XCTAssertEqual(source, sample.expected)
            XCTAssertEqual(view.selectedRange(), NSRange(location: sample.caret, length: 0), source)
        }
    }
}
