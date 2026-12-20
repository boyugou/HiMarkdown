import Foundation
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The pure editing commands must never trap on boundary selections (caret at
/// end of document, empty document, full-document selection, multi-byte
/// boundaries) and any edit they return must have an in-bounds replacement
/// range that applies cleanly. Mirrors the parser robustness sweep for the
/// edit layer (goal: product-grade reliability).
final class MarkdownEditCommandRobustnessTests: XCTestCase {
    private let documents = [
        "",
        " ",
        "\n",
        "plain paragraph",
        "# Heading",
        "- item\n- item2",
        "1. one\n2. two",
        "- [ ] task",
        "> quote",
        "| a | b |\n| - | - |\n| c | d |",
        "```\ncode\n```",
        "**bold** and _italic_ and `code`",
        "[link](url) ![img](src)",
        "$$\n\\frac{1}{2}\n$$",
        "粗体 emoji 🎉 mixed",
        "text with trailing spaces   "
    ]

    /// Every length-respecting selection worth probing for a given text.
    private func edgeRanges(for text: String) -> [NSRange] {
        let length = (text as NSString).length
        var ranges: [NSRange] = [
            NSRange(location: 0, length: 0),
            NSRange(location: length, length: 0),
            NSRange(location: 0, length: length),
            NSRange(location: length / 2, length: 0)
        ]
        if length >= 2 {
            ranges.append(NSRange(location: length / 2, length: length - length / 2))
            ranges.append(NSRange(location: 1, length: length - 1))
        }
        return ranges
    }

    private func invalidRanges(for text: String) -> [NSRange] {
        let length = (text as NSString).length
        return [
            NSRange(location: -1, length: 0),
            NSRange(location: 0, length: -1),
            NSRange(location: length + 1, length: 0),
            NSRange(location: length, length: 1),
            NSRange(location: NSNotFound, length: 0)
        ]
    }

    private func assertBlockEditApplies(
        _ edit: MarkdownBlockEdit?,
        to text: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let edit else { return }
        assertEditApplies(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit,
            to: text,
            file: file,
            line: line
        )
    }

    private func assertInlineEditApplies(
        _ edit: MarkdownInlineEdit?,
        to text: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let edit else { return }
        assertEditApplies(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit,
            to: text,
            file: file,
            line: line
        )
    }

    /// Validates both the replacement range and — crucially — the post-edit
    /// caret. The apply path silently drops an edit whose `selectedRangeAfterEdit`
    /// is out of bounds, so a caret-math off-by-one would otherwise ship as
    /// "command does nothing" with green tests.
    private func assertEditApplies(
        replacementRange: NSRange,
        replacementString: String,
        selectedRangeAfterEdit: NSRange,
        to text: String,
        file: StaticString,
        line: UInt
    ) {
        let length = (text as NSString).length
        XCTAssertGreaterThanOrEqual(replacementRange.location, 0, file: file, line: line)
        XCTAssertLessThanOrEqual(replacementRange.location + replacementRange.length, length, file: file, line: line)
        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: replacementRange, with: replacementString)  // must not trap
        let editedLength = length - replacementRange.length + (replacementString as NSString).length
        XCTAssertTrue(
            MarkdownSelectionRangeValidator.isValid(selectedRangeAfterEdit, sourceLength: editedLength),
            "post-edit caret \(selectedRangeAfterEdit) is out of bounds for length \(editedLength)",
            file: file, line: line
        )
    }

    func testBlockEditorsSurviveEdgeSelections() {
        for text in documents {
            for range in edgeRanges(for: text) {
                assertBlockEditApplies(
                    MarkdownBlockEditor.thematicBreakEdit(text: text, selectedRange: range),
                    to: text
                )
                for level in 0...6 {
                    assertBlockEditApplies(
                        MarkdownBlockEditor.headingEdit(text: text, selectedRange: range, level: level),
                        to: text
                    )
                }
                assertBlockEditApplies(MarkdownBlockEditor.returnEdit(text: text, selectedRange: range), to: text)
                assertBlockEditApplies(MarkdownBlockEditor.fencedCodeEdit(text: text, selectedRange: range), to: text)
                assertBlockEditApplies(MarkdownBlockEditor.orderedListEdit(text: text, selectedRange: range), to: text)
                assertBlockEditApplies(
                    MarkdownBlockEditor.unorderedListEdit(text: text, selectedRange: range),
                    to: text
                )
                assertBlockEditApplies(MarkdownBlockEditor.blockquoteEdit(text: text, selectedRange: range), to: text)
                assertBlockEditApplies(
                    MarkdownBlockEditor.hardLineBreakEdit(text: text, selectedRange: range),
                    to: text
                )
                assertBlockEditApplies(
                    MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(text: text, selectedRange: range),
                    to: text
                )
                _ = MarkdownHeadingLevelDetector.currentLevel(text: text, selectedRange: range)
            }
        }
    }

    func testBlockEditorsRejectInvalidSelectionsWithoutTrapping() {
        for text in documents {
            for range in invalidRanges(for: text) {
                XCTAssertNil(MarkdownBlockEditor.thematicBreakEdit(text: text, selectedRange: range))
                for level in 0...6 {
                    XCTAssertNil(MarkdownBlockEditor.headingEdit(text: text, selectedRange: range, level: level))
                }
                XCTAssertNil(MarkdownBlockEditor.returnEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownBlockEditor.fencedCodeEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownBlockEditor.orderedListEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownBlockEditor.unorderedListEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownBlockEditor.blockquoteEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownBlockEditor.hardLineBreakEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(text: text, selectedRange: range))
            }
        }
    }

    func testListAndQuoteAddDoNotShiftCaretIntoUnchangedFirstLine() {
        // When the first selected line already carries the marker, the ADD pass
        // leaves it unchanged, so the selection start must stay at 0 rather than
        // jumping forward by the marker width into that line.
        let cases: [(String, (String, NSRange) -> MarkdownBlockEdit?)] = [
            ("- a\nb\n", MarkdownBlockEditor.unorderedListEdit),
            ("> a\nb\n", MarkdownBlockEditor.blockquoteEdit),
            ("1. a\nb\n", MarkdownBlockEditor.orderedListEdit),
        ]
        for (text, edit) in cases {
            guard let result = edit(text, NSRange(location: 0, length: 6)) else {
                XCTFail("expected an edit for \(text)")
                continue
            }
            XCTAssertEqual(
                result.selectedRangeAfterEdit.location,
                0,
                "caret jumped into the unchanged first line for \(text)"
            )
        }
    }

    func testTypingEmphasisOverTrailingWhitespaceHoistsItOutside() {
        // Typing `*`/`_` over a selection with edge whitespace must hoist it
        // outside the pair (a delimiter next to whitespace is non-flanking and
        // renders literally); code/quote/bracket pairs keep the interior space.
        func applied(_ text: String, _ length: Int, _ delimiter: String) -> String {
            guard let edit = MarkdownPairedDelimiterTyping.edit(
                text: text,
                selectedRange: NSRange(location: 0, length: length),
                delimiter: delimiter
            ) else {
                return "nil"
            }
            return (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        }
        XCTAssertEqual(applied("word ", 5, "*"), "*word* ")
        XCTAssertEqual(applied(" word", 5, "_"), " _word_")
        XCTAssertEqual(applied("word", 4, "*"), "*word*")       // no edge whitespace: unchanged
        XCTAssertEqual(applied("word ", 5, "("), "(word )")     // bracket keeps interior space
        XCTAssertEqual(applied("word ", 5, "`"), "`word `")     // code keeps interior space
    }

    func testInlineEditorsSurviveEdgeSelections() {
        for text in documents {
            for range in edgeRanges(for: text) {
                for style in [MarkdownInlineStyle.code, .emphasis, .strong, .strikethrough] {
                    assertInlineEditApplies(
                        MarkdownInlineEditor.edit(text: text, selectedRange: range, style: style),
                        to: text
                    )
                }
                assertInlineEditApplies(
                    MarkdownInlineEditor.emptyPairDeletionEdit(text: text, selectedRange: range),
                    to: text
                )
                assertInlineEditApplies(
                    MarkdownInlineEditor.emptyPairForwardDeletionEdit(text: text, selectedRange: range),
                    to: text
                )
                assertInlineEditApplies(MarkdownInlineEditor.imageEdit(text: text, selectedRange: range), to: text)
                assertInlineEditApplies(MarkdownInlineEditor.linkEdit(text: text, selectedRange: range), to: text)
                for delimiter in ["*", "_", "`", "[", "(", "~"] {
                    assertInlineEditApplies(
                        MarkdownPairedDelimiterTyping.edit(text: text, selectedRange: range, delimiter: delimiter),
                        to: text
                    )
                }
                assertBlockEditApplies(MarkdownClearFormatter.edit(text: text, selectedRange: range), to: text)
            }
        }
    }

    func testInlineEditorsRejectInvalidSelectionsWithoutTrapping() {
        for text in documents {
            for range in invalidRanges(for: text) {
                for style in [MarkdownInlineStyle.code, .emphasis, .strong, .strikethrough] {
                    XCTAssertNil(MarkdownInlineEditor.edit(text: text, selectedRange: range, style: style))
                }
                XCTAssertNil(MarkdownInlineEditor.emptyPairDeletionEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownInlineEditor.emptyPairForwardDeletionEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownInlineEditor.imageEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownInlineEditor.linkEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownInlineEditor.linkEdit(
                    text: text,
                    selectedRange: range,
                    destination: "https://example.com"
                ))
                for delimiter in ["*", "_", "`", "[", "(", "~"] {
                    XCTAssertNil(MarkdownPairedDelimiterTyping.edit(
                        text: text,
                        selectedRange: range,
                        delimiter: delimiter
                    ))
                }
                XCTAssertNil(MarkdownClearFormatter.edit(text: text, selectedRange: range))
            }
        }
    }

    func testTableEditorsSurviveEdgeSelections() {
        for text in documents {
            for range in edgeRanges(for: text) {
                assertBlockEditApplies(
                    MarkdownTableEditor.insertRowEdit(text: text, selectedRange: range, below: true),
                    to: text
                )
                assertBlockEditApplies(
                    MarkdownTableEditor.insertRowEdit(text: text, selectedRange: range, below: false),
                    to: text
                )
                assertBlockEditApplies(
                    MarkdownTableEditor.insertColumnEdit(text: text, selectedRange: range, after: true),
                    to: text
                )
                assertBlockEditApplies(
                    MarkdownTableEditor.insertColumnEdit(text: text, selectedRange: range, after: false),
                    to: text
                )
                assertBlockEditApplies(MarkdownTableEditor.deleteRowEdit(text: text, selectedRange: range), to: text)
                assertBlockEditApplies(MarkdownTableEditor.deleteColumnEdit(text: text, selectedRange: range), to: text)
                _ = MarkdownTableEditor.tabNavigation(text: text, selectedRange: range, isBackward: false)
                _ = MarkdownTableEditor.tabNavigation(text: text, selectedRange: range, isBackward: true)
                _ = MarkdownTableEditor.isInsideTable(text: text, location: range.location)
            }
        }
    }

    func testTableEditorsRejectInvalidSelectionsWithoutTrapping() {
        for text in documents {
            for range in invalidRanges(for: text) {
                XCTAssertNil(MarkdownTableEditor.insertRowEdit(text: text, selectedRange: range, below: true))
                XCTAssertNil(MarkdownTableEditor.insertRowEdit(text: text, selectedRange: range, below: false))
                XCTAssertNil(MarkdownTableEditor.insertColumnEdit(text: text, selectedRange: range, after: true))
                XCTAssertNil(MarkdownTableEditor.insertColumnEdit(text: text, selectedRange: range, after: false))
                XCTAssertNil(MarkdownTableEditor.deleteRowEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownTableEditor.deleteColumnEdit(text: text, selectedRange: range))
                XCTAssertNil(MarkdownTableEditor.tabNavigation(text: text, selectedRange: range, isBackward: false))
                XCTAssertNil(MarkdownTableEditor.tabNavigation(text: text, selectedRange: range, isBackward: true))
            }
        }
    }
}
