import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Backspace/forward-delete between the delimiters of an empty pair removes
/// both sides in one press. The set must cover every pair the wrap commands
/// can leave at the caret — including Inline Math (`$|$`), display math
/// (`$$|$$`), and Highlight (`==|==`) — or the command's own pair strands a
/// closer the user has to hunt down.
final class MarkdownEmptyPairDeletionTests: XCTestCase {
    private func backward(_ text: String, caret: Int) -> MarkdownInlineEdit? {
        MarkdownEmptyPairDeletion.backwardEdit(text: text, selectedRange: NSRange(location: caret, length: 0))
    }

    private func forward(_ text: String, caret: Int) -> MarkdownInlineEdit? {
        MarkdownEmptyPairDeletion.forwardEdit(text: text, selectedRange: NSRange(location: caret, length: 0))
    }

    func testBackspaceDeletesEmptyInlineMathPair() throws {
        let edit = try XCTUnwrap(backward("a $$ b", caret: 3))
        XCTAssertEqual(edit.replacementRange, NSRange(location: 2, length: 2))
        XCTAssertEqual(edit.replacementString, "")
        XCTAssertEqual(edit.selectedRangeAfterEdit, NSRange(location: 2, length: 0))
    }

    func testBackspaceDeletesEmptyDisplayMathPair() throws {
        let edit = try XCTUnwrap(backward("a $$$$ b", caret: 4))
        XCTAssertEqual(edit.replacementRange, NSRange(location: 2, length: 4))
    }

    func testBackspaceDeletesEmptyHighlightPair() throws {
        let edit = try XCTUnwrap(backward("a ==== b", caret: 4))
        XCTAssertEqual(edit.replacementRange, NSRange(location: 2, length: 4))
    }

    func testForwardDeleteDeletesEmptyInlineMathPair() throws {
        let edit = try XCTUnwrap(forward("a $$ b", caret: 2))
        XCTAssertEqual(edit.replacementRange, NSRange(location: 2, length: 2))
    }

    func testForwardDeleteDeletesEmptyHighlightPair() throws {
        let edit = try XCTUnwrap(forward("a ==== b", caret: 2))
        XCTAssertEqual(edit.replacementRange, NSRange(location: 2, length: 4))
    }

    func testBackspaceStillDeletesEmptyBoldPair() throws {
        let edit = try XCTUnwrap(backward("a **** b", caret: 4))
        XCTAssertEqual(edit.replacementRange, NSRange(location: 2, length: 4))
    }

    func testEscapedDollarIsNotPaired() {
        XCTAssertNil(backward("a \\$$ b", caret: 4), "escaped opener stays literal")
    }

    func testBackspaceNeverPairsDelimitersFromNonemptyFormatting() {
        for (source, caret) in [
            ("**a***b*", 5), ("*a***b**", 3),
            ("**text**", 1), ("**text**", 7),
            ("***text***", 1), ("***text***", 2),
            ("__*one***two** end__", 7), ("~~a~~~~b~~", 5)
        ] {
            XCTAssertNil(backward(source, caret: caret), "Not an empty pair: \(source) at \(caret)")
        }
    }

    func testForwardDeleteNeverPairsDelimitersFromNonemptyFormatting() {
        for (source, caret) in [
            ("**text**", 0), ("**text**", 6),
            ("**a***b*", 3), ("*a***b**", 2),
            ("__*one***two** end__", 6), ("~~a~~~~b~~", 3)
        ] {
            XCTAssertNil(forward(source, caret: caret), "Not an empty pair: \(source) at \(caret)")
        }
    }

    func testEmptyPairInsideExistingFormattingStillDeletes() throws {
        let edit = try XCTUnwrap(backward("__**__", caret: 3))
        XCTAssertEqual(edit.replacementRange, NSRange(location: 2, length: 2))
        XCTAssertEqual(edit.selectedRangeAfterEdit, NSRange(location: 2, length: 0))
    }

    func testOrdinaryDeletionNeverRequestsAParse() {
        let source = String(repeating: "plain prose ", count: 1_000)
        let caret = NSRange(location: 120, length: 0)
        let unexpectedParse: () -> [MarkdownSpan] = { XCTFail("Ordinary deletion must not parse"); return [] }
        XCTAssertNil(MarkdownEmptyPairDeletion.backwardEdit(
            text: source,
            selectedRange: caret,
            protectedSpans: unexpectedParse
        ))
        XCTAssertNil(MarkdownEmptyPairDeletion.forwardEdit(
            text: source,
            selectedRange: caret,
            protectedSpans: unexpectedParse
        ))
    }

    func testLiteralPairInsideInlineCodeIsNotAutoDeleted() {
        XCTAssertNil(backward("`a ** b`", caret: 4))
        XCTAssertNil(forward("`a ** b`", caret: 3))
    }
}
