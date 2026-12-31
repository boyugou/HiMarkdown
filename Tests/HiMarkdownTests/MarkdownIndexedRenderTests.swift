import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownIndexedRenderTests: XCTestCase {
    func testFenceLineEndingsKeepTheirDirectionInIsolation() {
        let renderer = MarkdownAttributeRenderer()
        let text = "~~~swift\r\nx\r\n~~~\r\nAfter"
        let document = renderer.parse(text)
        for (offset, expected) in [(9, MarkdownCodeFenceEdge.opening), (17, .closing)] {
            let window = NSRange(location: offset, length: 1)
            let partial = renderer.render(document: document, width: 500, restrictedTo: window)
            XCTAssertEqual(
                partial.attribute(.hiMarkdownCodeFenceEdge, at: offset, effectiveRange: nil) as? MarkdownCodeFenceEdge,
                expected
            )
        }
        let draft = renderer.render("~~~", width: 500, activeRanges: [NSRange(location: 3, length: 0)])
        XCTAssertNil(draft.attribute(.hiMarkdownCodeFenceEdge, at: 0, effectiveRange: nil))
    }

    func testIndexedWindowsMatchFullRenderAtLineAndUnicodeBoundaries() {
        let lines = [
            "# Title",
            "",
            "First **bold** paragraph with `code`.",
            "soft line with \u{4F60}\u{597D} \u{1F600} cafe\u{301}.",
            "",
            "",
            "```swift",
            "let value = 1",
            "",
            "print(value)",
            "```",
            "",
            "Last paragraph."
        ]
        let renderer = MarkdownAttributeRenderer()
        for newline in ["\n", "\r\n", "\r"] {
            let prefix = String(repeating: "Unrelated paragraph.\(newline)\(newline)", count: 30)
            let source = prefix + lines.joined(separator: newline) + newline
            let document = renderer.parse(source)
            let blocks = MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
            let spans = MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans)
            let blockIndex = MarkdownSourceRangeIndex(sourceOrderedRanges: blocks.map(\.sourceRange))
            let spanIndex = MarkdownSourceRangeIndex(sourceOrderedRanges: spans.map(\.sourceRange))
            let full = renderer.render(document: document, width: 800)
            for location in prefix.utf16.count..<source.utf16.count {
                let window = NSRange(location: location, length: 1)
                let partial = renderer.render(
                    document: document, width: 800, restrictedTo: window,
                    sourceOrderedBlocks: blocks, sourceOrderedSpans: spans,
                    sourceOrderedBlockIndex: blockIndex, sourceOrderedSpanIndex: spanIndex
                )
                let divergence = RenderFingerprint.firstDivergence(
                    partial.attributedSubstring(from: window), full.attributedSubstring(from: window)
                )
                guard divergence == nil else {
                    return XCTFail(
                        "Window \(window) with \(newline.debugDescription): \(String(describing: divergence))"
                    )
                }
                XCTAssertEqual(Array(partial.string.utf8), Array(source.utf8))
            }
        }
    }

    func testSpellCheckWindowKeepsEnclosingBlocksAndSpans() {
        let source = String(repeating: "a", count: 200)
        let blocks = [
            MarkdownBlock(
                kind: .fencedCodeBlock(language: nil),
                sourceRange: .init(location: 0, length: 150),
                markupRange: nil,
                contentRange: .init(location: 0, length: 150)
            ),
            MarkdownBlock(
                kind: .paragraph,
                sourceRange: .init(location: 10, length: 10),
                markupRange: nil,
                contentRange: .init(location: 10, length: 10)
            )
        ]
        let spans = [MarkdownSpan(
            kind: .code,
            sourceRange: .init(location: 1, length: 149),
            openingMarkupRange: .init(location: 1, length: 1),
            contentRange: .init(location: 2, length: 147),
            closingMarkupRange: .init(location: 149, length: 1)
        )]
        let document = ParsedMarkdown(source: source, blocks: blocks, spans: spans)
        let window = NSRange(location: 80, length: 1)
        XCTAssertEqual(
            MarkdownSpellCheckExclusion.ranges(
                in: document, restrictedTo: window, sourceOrderedBlocks: blocks, sourceOrderedSpans: spans,
                sourceOrderedBlockIndex: MarkdownSourceRangeIndex(sourceOrderedRanges: blocks.map(\.sourceRange)),
                sourceOrderedSpanIndex: MarkdownSourceRangeIndex(sourceOrderedRanges: spans.map(\.sourceRange))
            ),
            MarkdownSpellCheckExclusion.ranges(in: document, restrictedTo: window)
        )
    }

    func testDocumentReplacementAndPrefixEditsRefreshCachedIndexes() throws {
        let live = MarkdownTextViewContainer()
        live.frame = NSRect(x: 0, y: 0, width: 800, height: 500)
        let reference = MarkdownTextViewContainer()
        reference.frame = live.frame
        for count in [100, 4, 60] {
            live.updateText(String(repeating: "Paragraph **bold** and `code`.\n\n", count: count) + "Tail paragraph.")
            for insertion in ["\u{1F600}", "x", "\n"] {
                let range = NSRange(location: 3, length: 0)
                live.textView.textStorage?.replaceCharacters(in: range, with: insertion)
                live.recordPendingSourceEdit(affectedRange: range)
                live.textView.setSelectedRange(NSRange(
                    location: (live.textView.string as NSString).length - 4,
                    length: 0
                ))
                live.applyMarkdownRendering(preservingSelection: true)
                reference.updateText(live.textView.string)
                reference.textView.setSelectedRange(live.textView.selectedRange())
                reference.clearLastRenderedParseState()
                reference.applyMarkdownRendering(preservingSelection: true)
                let actual = try XCTUnwrap(live.textView.textStorage)
                let expected = try XCTUnwrap(reference.textView.textStorage)
                XCTAssertNil(RenderFingerprint.firstDivergence(actual, expected))
            }
        }
    }
}
