import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Property sweep for whole-selection indent/outdent across multi-line
/// documents. Two invariants the grid-snap logic must hold:
/// 1. Inverse: for grid-aligned content, outdent(indent(doc)) == doc.
/// 2. Content preservation: (out)dent only rewrites a line's leading
///    whitespace — the trimmed text of every line is unchanged, and lines that
///    are not list/quote items are untouched entirely.
final class MarkdownIndentationPropertyTests: XCTestCase {
    /// Applies a whole-document (out)dent and returns the new text, or the input
    /// unchanged when the edit is a no-op.
    private func applyAll(_ text: String, _ direction: MarkdownBlockIndentationDirection) -> String {
        let full = NSRange(location: 0, length: (text as NSString).length)
        guard let edit = MarkdownBlockEditor.indentationEdit(text: text, selectedRange: full, direction: direction) else {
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

    func testIndentThenOutdentRoundTripsForGridAlignedContent() {
        for doc in documents {
            let indented = applyAll(doc, .indent)
            let restored = applyAll(indented, .outdent)
            XCTAssertEqual(restored, doc, "outdent(indent(x)) != x for \(doc.debugDescription)")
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
            XCTAssertEqual(applyAll(flattened, .outdent), flattened, "outdent not idempotent for \(doc.debugDescription)")
        }
    }

    private func trimmedLines(_ text: String) -> [String] {
        text.components(separatedBy: "\n").map { line in
            String(line.drop(while: { $0 == " " || $0 == "\t" }))
        }
    }
}
