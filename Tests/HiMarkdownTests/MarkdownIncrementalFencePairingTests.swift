import XCTest
import MarkdownCore
@testable import MarkdownRender

/// Backtick runs that belong to a fenced code block (its delimiter lines and
/// content) are consumed by block parsing and never pair with inline code, so
/// they must not make an edit elsewhere look like it could re-pair spans. When
/// they did, typing in any paragraph with inline code after the first fence
/// re-parsed the whole document on every keystroke.
final class MarkdownIncrementalFencePairingTests: XCTestCase {
    private let parser = MarkdownParser()

    private func document(withParagraph paragraph: String) -> String {
        let filler = String(repeating: "Filler paragraph with plain words.\n\n", count: 40)
        // An earlier fenced block puts structural backtick runs before the edit.
        let earlierFence = "```sh\necho prefix\n```\n\n"
        return earlierFence + filler + "```swift\nlet value = 1\nprint(value)\n```\n\n" + paragraph + "\n\n" + filler
    }

    private func incrementalResult(
        for base: String, typing inserted: String, after anchor: String
    ) -> (result: MarkdownParser.IncrementalParseResult, full: ParsedMarkdown) {
        let prior = parser.parse(base)
        let ns = base as NSString
        let location = ns.range(of: anchor).location + (anchor as NSString).length
        let edited = ns.replacingCharacters(in: NSRange(location: location, length: 0), with: inserted)
        let window = MarkdownReparseWindowPlanner().reparseRange(
            source: edited, parsedBlocks: prior.blocks,
            editRange: NSRange(location: location, length: (inserted as NSString).length),
            editDelta: (inserted as NSString).length
        )
        return (
            parser.parseIncrementalWithSliceBlocks(source: edited, prior: prior, safeRange: window),
            parser.parse(edited)
        )
    }

    func testTypingInAParagraphWithInlineCodeAfterAFenceStaysIncremental() {
        let base = document(withParagraph: "Call `render()` and then keep writing prose here")
        let (result, full) = incrementalResult(for: base, typing: "x", after: "keep writing")

        XCTAssertNotNil(result.reparsedSliceBlocks, "the edit must splice instead of re-parsing the document")
        XCTAssertEqual(result.document.spans, full.spans)
        XCTAssertEqual(
            result.document.blocks.sorted { $0.sourceRange.location < $1.sourceRange.location },
            full.blocks.sorted { $0.sourceRange.location < $1.sourceRange.location }
        )
    }

    func testTypingInsideTheInlineCodeAfterAFenceStaysIncremental() {
        let base = document(withParagraph: "Call `render()` and then keep writing prose here")
        let (result, full) = incrementalResult(for: base, typing: "x", after: "Call `ren")

        XCTAssertNotNil(result.reparsedSliceBlocks)
        XCTAssertEqual(result.document.spans, full.spans)
    }

    func testAStrayTickInsideAFenceDoesNotChangeInlinePairingElsewhere() {
        let base = document(withParagraph: "Pair `these` ticks and finish the sentence")
            .replacingOccurrences(of: "let value = 1", with: "let tick = \"`\"")
        let (result, full) = incrementalResult(for: base, typing: "x", after: "finish the")

        XCTAssertEqual(result.document.spans, full.spans)
        XCTAssertEqual(full.spans.filter { if case .code = $0.kind { return true } else { return false } }.count, 1)
    }

    func testPairingChecksBothSidesOfTheUTF16ScanBoundary() {
        let body = document(withParagraph: "Call `render()` and keep writing")
        for offset in [4095, 4096, 4097] {
            let prefix = String(repeating: "界", count: offset - 2) + "🦊"
            XCTAssertEqual(prefix.utf16.count, offset)
            for marker in ["`", "x"] {
                let base = prefix + marker + "\n\n" + body
                let (result, full) = incrementalResult(for: base, typing: "x", after: "keep writing")
                XCTAssertEqual(result.reparsedSliceBlocks == nil, marker == "`", "offset \(offset)")
                XCTAssertEqual(result.document.spans, full.spans)
            }
        }
    }

    func testAnUnpairedTickOutsideCodeStillForcesAFullParse() {
        // A lone tick in a paragraph can pair with a tick typed elsewhere, so the
        // splice must stay conservative here.
        let base = document(withParagraph: "A lone ` tick here and `real code` later")
        let (result, full) = incrementalResult(for: base, typing: "x", after: "later")

        XCTAssertEqual(result.document.spans, full.spans)
    }
}
