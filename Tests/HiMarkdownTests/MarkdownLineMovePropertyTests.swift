import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Property sweep for line move (⌥↑ / ⌥↓). Two invariants:
/// 1. Inverse: moving a line down then moving it back up restores the document
///    exactly (and the reverse), at every interior caret position.
/// 2. Reordering only: a move never adds, drops, or alters a line — the
///    multiset of lines is preserved. Covers the terminator-less last line and
///    CRLF endings, where the ending handling is most delicate.
final class MarkdownLineMovePropertyTests: XCTestCase {
    private func applyMove(
        _ text: String,
        caret: Int,
        _ direction: MarkdownLineMoveDirection
    ) -> (text: String, caret: Int)? {
        guard let edit = MarkdownLineMoveEdit.edit(
            text: text, selectedRange: NSRange(location: caret, length: 0), direction: direction
        ) else { return nil }
        let mutable = NSMutableString(string: text)
        mutable.replaceCharacters(in: edit.replacementRange, with: edit.replacementString)
        return (mutable as String, edit.selectedRangeAfterEdit.location)
    }

    private let documents: [String] = [
        "a\nb\nc\n",
        "a\nb\nc",                                  // terminator-less last line
        "first\nsecond\nthird\nfourth\n",
        "- item one\n- item two\n- item three\n",
        "x\r\ny\r\nz\r\n",                            // CRLF
        "x\r\ny\r\nz",                                // CRLF, terminator-less last
        "solo\n",
        "para one\n\npara two\n",                    // blank line in the middle
        "1. a\n2. b\n3. c\n",
    ]

    func testMoveDownThenUpRestoresDocument() {
        for doc in documents {
            for caret in lineStartCarets(in: doc) {
                guard let down = applyMove(doc, caret: caret, .down) else { continue }
                guard let up = applyMove(down.text, caret: down.caret, .up) else {
                    XCTFail("move down succeeded but move up failed for \(doc.debugDescription) caret \(caret)")
                    continue
                }
                XCTAssertEqual(up.text, doc, "down-then-up != identity for \(doc.debugDescription) caret \(caret)")
            }
        }
    }

    func testMoveUpThenDownRestoresDocument() {
        for doc in documents {
            for caret in lineStartCarets(in: doc) {
                guard let up = applyMove(doc, caret: caret, .up) else { continue }
                guard let down = applyMove(up.text, caret: up.caret, .down) else {
                    XCTFail("move up succeeded but move down failed for \(doc.debugDescription) caret \(caret)")
                    continue
                }
                XCTAssertEqual(down.text, doc, "up-then-down != identity for \(doc.debugDescription) caret \(caret)")
            }
        }
    }

    func testMovePreservesLineMultiset() {
        for doc in documents {
            for caret in lineStartCarets(in: doc) {
                for direction in [MarkdownLineMoveDirection.up, .down] {
                    guard let moved = applyMove(doc, caret: caret, direction) else { continue }
                    XCTAssertEqual(
                        sortedLines(moved.text), sortedLines(doc),
                        "\(direction) changed the line multiset for \(doc.debugDescription) caret \(caret)"
                    )
                }
            }
        }
    }

    /// Caret positions at the start of each line (where a user would invoke a move).
    private func lineStartCarets(in text: String) -> [Int] {
        let ns = text as NSString
        var carets: [Int] = []
        var location = 0
        while location < ns.length {
            carets.append(location)
            let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
            location = lineRange.upperBound
        }
        return carets
    }

    /// Lines compared ignoring a trailing CR (CRLF docs keep the "\r" on split)
    /// so the multiset compares content, not ending bytes.
    private func sortedLines(_ text: String) -> [String] {
        text.components(separatedBy: "\n")
            .map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
            .sorted()
    }
}
