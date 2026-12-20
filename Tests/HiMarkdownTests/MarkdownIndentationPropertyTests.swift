import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Selection-level invariants for list indentation and its inverse.
final class MarkdownIndentationPropertyTests: XCTestCase {
    /// Applies a whole-document (out)dent and returns the new text, or the input
    /// unchanged when the edit is a no-op.
    private func applyAll(_ text: String, _ direction: MarkdownBlockIndentationDirection) -> String {
        let full = NSRange(location: 0, length: (text as NSString).length)
        guard let edit = MarkdownBlockEditor.indentationEdit(text: text, selectedRange: full, direction: direction)
        else {
            return text
        }
        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return mutable as String
    }

    private let documents: [String] = [
        "- a\n- b\n- c\n",
        "- a\n  - b\n    - c\n",                 // nested, grid-aligned
        "1. one\n2. two\n",
        "> quote one\n> quote two\n",
        "- list\nplain paragraph\n- more\n",     // paragraph between items (untouched)
        "  - already indented\n  - sibling\n",
        "- a\n\n- b\n",                            // blank line between items
        "# Heading\n\n- item\n\nText.\n",         // heading + paragraph + item
        "    - deep\n  - shallow\n- root\n",      // mixed grid depths
        "- a\r\n- b\r\n",                          // CRLF line endings
        "no list here\njust text\n",              // nothing indentable
    ]

    func testIndentThenOutdentRoundTripsForSelectedItemsWithAParent() {
        let samples = [
            ("- root\n- item", "item"),
            ("- root\n  - sibling\n  - item", "item"),
            ("99. root\r\n- item\r\n  - child", "item"),
            ("- [ ] root\n- [x] item", "item"),
        ]
        for (source, item) in samples {
            let anchor = NSRange(location: (source as NSString).range(of: item).upperBound, length: 0)
            guard let move = MarkdownBlockEditor
                .indentationEdit(text: source, selectedRange: anchor, direction: .indent) else {
                XCTFail("Missing indent edit for \(source.debugDescription)")
                continue
            }
            let nested = (source as NSString).replacingCharacters(
                in: move.replacementRange,
                with: move.replacementString
            )
            guard let undo = MarkdownBlockEditor.indentationEdit(
                text: nested,
                selectedRange: move.selectedRangeAfterEdit,
                direction: .outdent
            ) else {
                XCTFail("Missing outdent edit for \(nested.debugDescription)")
                continue
            }
            XCTAssertEqual(
                (nested as NSString).replacingCharacters(in: undo.replacementRange, with: undo.replacementString),
                source
            )
            XCTAssertEqual(undo.selectedRangeAfterEdit, anchor)
        }
    }

    func testIndentPreservesTrimmedLineContent() {
        for doc in documents {
            for direction in [MarkdownBlockIndentationDirection.indent, .outdent] {
                let edited = applyAll(doc, direction)
                XCTAssertEqual(
                    trimmedLines(edited), trimmedLines(doc),
                    "\(direction) changed non-whitespace content for \(doc.debugDescription)"
                )
            }
        }
    }

    func testOutdentIsIdempotentAtColumnZero() {
        // Once every indentable line is at column 0, a further outdent is a no-op.
        for doc in documents {
            let flattened = applyAll(applyAll(applyAll(doc, .outdent), .outdent), .outdent)
            XCTAssertEqual(
                applyAll(flattened, .outdent),
                flattened,
                "outdent not idempotent for \(doc.debugDescription)"
            )
        }
    }

    private func trimmedLines(_ text: String) -> [String] {
        text.components(separatedBy: "\n").map { line in
            String(line.drop(while: { $0 == " " || $0 == "\t" }))
        }
    }
}
