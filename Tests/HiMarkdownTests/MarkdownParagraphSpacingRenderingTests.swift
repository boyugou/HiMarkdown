import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownParagraphSpacingRenderingTests: XCTestCase {
    func testParagraphSeparatorBlankLineCollapsesToSpacingInRenderedMode() {
        let source = "First paragraph.\n\nSecond paragraph."
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let blankLineBreak = (source as NSString).range(of: "\n\n").location + 1

        let style = rendered.attribute(.paragraphStyle, at: blankLineBreak, effectiveRange: nil) as? NSParagraphStyle
        let separatorMarker = rendered.attribute(
            NSAttributedString.Key("HiMarkdownParagraphSeparatorBlank"),
            at: blankLineBreak,
            effectiveRange: nil
        )

        XCTAssertLessThanOrEqual(style?.minimumLineHeight ?? .greatestFiniteMagnitude, 1.5)
        XCTAssertLessThanOrEqual(style?.maximumLineHeight ?? .greatestFiniteMagnitude, 1.5)
        XCTAssertNotNil(separatorMarker)
        XCTAssertEqual(rendered.string, source)
    }

    func testTrailingSeparatorCollapsesBeforeTypingButExtraBlankLinesStayVisible() {
        let renderer = MarkdownAttributeRenderer()
        for newline in ["\n", "\r\n", "\r"] {
            for suffix in ["", newline, "Next", newline + "Next"] {
                let source = "Text" + newline + newline + suffix
                let rendered = renderer.render(source, width: 700)
                var separators: [NSRange] = []
                rendered.enumerateAttribute(
                    .hiMarkdownParagraphSeparatorBlank,
                    in: NSRange(location: 0, length: rendered.length)
                ) { value, range, _ in
                    if value != nil { separators.append(range) }
                }
                XCTAssertEqual(
                    separators,
                    [NSRange(location: 4 + newline.utf16.count, length: newline.utf16.count)],
                    source.debugDescription
                )
            }
        }
    }

    private func separatorHeight(_ rendered: NSAttributedString, after text: String) -> CGFloat? {
        let blank = NSMaxRange((rendered.string as NSString).range(of: text)) + 1
        let style = rendered.attribute(.paragraphStyle, at: blank, effectiveRange: nil) as? NSParagraphStyle
        return style?.minimumLineHeight
    }

    func testTextBelowATableHasRoomAboveIt() throws {
        let renderer = MarkdownAttributeRenderer()
        let lastRow = "| c | d |"
        let headed = "| A | B |\n| --- | --- |\n\(lastRow)\n\n"
        let headerless = "| --- | --- |\n\(lastRow)\n\n"
        for table in [headed, headerless] {
            for next in ["After", "- item", "1. item", "- [ ] task", "> quote", ""] {
                let rendered = renderer.render(table + next, width: 700)
                let height = try XCTUnwrap(separatorHeight(rendered, after: lastRow))
                XCTAssertGreaterThan(height, 8, (table + next).debugDescription)
            }
            for next in ["# Heading", "```\ncode\n```", "| E | F |\n| --- | --- |\n"] {
                let rendered = renderer.render(table + next, width: 700)
                let height = try XCTUnwrap(separatorHeight(rendered, after: lastRow))
                XCTAssertLessThan(height, 1, "\(next.debugDescription) brings its own space")
            }
        }
        let plain = renderer.render("Text\n\nAfter", width: 700)
        XCTAssertLessThan(try XCTUnwrap(separatorHeight(plain, after: "Text")), 1)
    }

    func testACalloutHasTheSameRoomOnBothSides() throws {
        let callout = "> [!NOTE]\n> Inside."
        let source = "Text\n\n\(callout)\n\nAfter"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        func gap(below text: String) throws -> CGFloat {
            let location = (source as NSString).range(of: text).location
            let style = rendered.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
            return try XCTUnwrap(style).paragraphSpacing + XCTUnwrap(separatorHeight(rendered, after: text))
        }
        let above = try gap(below: "Text")
        XCTAssertGreaterThan(above, 12)
        XCTAssertEqual(above, try gap(below: "Inside."), accuracy: 2)
    }

    func testLeadingBlankLinesAndUnterminatedWhitespaceKeepTheirHeight() {
        let renderer = MarkdownAttributeRenderer()
        for source in ["\n\n", "\n\nText", "Text\n  "] {
            let rendered = renderer.render(source, width: 700)
            rendered.enumerateAttribute(
                .hiMarkdownParagraphSeparatorBlank,
                in: NSRange(location: 0, length: rendered.length)
            ) { value, _, _ in
                XCTAssertNil(value, source.debugDescription)
            }
        }
    }

    func testSoftWrappedParagraphInteriorLinesDropTrailingGap() {
        // One logical paragraph written across three source lines, then a real
        // paragraph break, then another paragraph.
        let source = "Line one of the paragraph.\nLine two of the paragraph.\nLine three is the last.\n\nNext paragraph here."
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let ns = source as NSString

        func spacing(at substring: String) -> CGFloat {
            let loc = ns.range(of: substring).location
            let style = rendered.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle
            return style?.paragraphSpacing ?? -1
        }

        // Interior soft-wrapped lines: no trailing paragraph gap.
        XCTAssertEqual(
            spacing(at: "Line one"),
            0,
            accuracy: 0.001,
            "first interior line of a soft-wrapped paragraph kept the full paragraph gap"
        )
        XCTAssertEqual(
            spacing(at: "Line two"),
            0,
            accuracy: 0.001,
            "interior line of a soft-wrapped paragraph kept the full paragraph gap"
        )
        // The paragraph's last line keeps the trailing gap that separates it from
        // the next block.
        XCTAssertEqual(
            spacing(at: "Line three"),
            7,
            accuracy: 0.001,
            "the paragraph's last line lost its trailing gap"
        )
        XCTAssertEqual(rendered.string, source)
    }

    func testListItemLazyContinuationLineIsIndented() {
        let source = "1. First item line\n   continuation line\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contLoc = (source as NSString).range(of: "continuation").location
        let style = rendered.attribute(.paragraphStyle, at: contLoc, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertGreaterThan(
            style?.firstLineHeadIndent ?? 0,
            0,
            "a lazy continuation line should be indented under the list item, not flush at the margin"
        )
        XCTAssertEqual(rendered.string, source)
    }

    func testParagraphAfterListIsNotTreatedAsContinuation() {
        let source = "1. Item\n\nA normal paragraph at the margin.\n"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let pLoc = (source as NSString).range(of: "normal").location
        let style = rendered.attribute(.paragraphStyle, at: pLoc, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(
            style?.firstLineHeadIndent ?? 0,
            0,
            accuracy: 0.5,
            "a non-indented paragraph after a list stays at the margin"
        )
    }

    func testBlankLineInsideFencedCodeBlockKeepsCodeLineHeight() {
        let source = "```swift\nlet value = 1\n\nprint(value)\n```"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let blankLineBreak = (source as NSString).range(of: "\n\n").location + 1

        let style = rendered.attribute(.paragraphStyle, at: blankLineBreak, effectiveRange: nil) as? NSParagraphStyle
        let separatorMarker = rendered.attribute(
            NSAttributedString.Key("HiMarkdownParagraphSeparatorBlank"),
            at: blankLineBreak,
            effectiveRange: nil
        )

        XCTAssertEqual(style?.lineHeightMultiple ?? 0, 1.25, accuracy: 0.001)
        XCTAssertNil(separatorMarker)
        XCTAssertEqual(rendered.string, source)
    }

    // The renderer now reuses the pipeline's source-ordered reparse blocks for
    // paragraph-separator neighbor probing instead of re-sorting document.blocks
    // on every render. That ordering breaks equal-location ties longer-first,
    // whereas the previous in-renderer sort broke them shorter-first. Prove the
    // tie-break difference never changes which blank lines collapse to spacing,
    // across a corpus that includes the large performance fixture.
    func testParagraphSeparatorOrderingTieBreakIsBehaviorNeutral() {
        var corpus = [
            "First paragraph.\n\nSecond paragraph.",
            "# Heading\n\nBody\n\n\nMore body after two blanks.",
            "Lead-in.\n\n```swift\nlet value = 1\n\nprint(value)\n```\n\nTrailer.",
            "- a\n- b\n\n- c\n\nparagraph",
            "> quote\n\n> second quote\n\ntext",
            "$$\na = b\n$$\n\nprose\n\n$$\nc = d\n$$",
            "---\ntitle: x\n---\n\nbody\n\n<div>raw</div>\n\nafter",
            "\n\nLeading blanks before content.\n\nTrailing.\n\n"
        ]
        if let fixture = Self.performanceFixtureSource() {
            corpus.append(fixture)
        }

        let renderer = MarkdownAttributeRenderer()
        for source in corpus {
            let document = MarkdownParser().parse(source)
            let shorterFirst = document.blocks.sorted { lhs, rhs in
                if lhs.sourceRange.location == rhs.sourceRange.location {
                    return lhs.sourceRange.length < rhs.sourceRange.length
                }
                return lhs.sourceRange.location < rhs.sourceRange.location
            }
            let plannerOrdered = MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)

            let shorterMarkers = separatorBlankRanges(
                renderer: renderer, document: document, orderedBlocks: shorterFirst, source: source
            )
            let plannerMarkers = separatorBlankRanges(
                renderer: renderer, document: document, orderedBlocks: plannerOrdered, source: source
            )
            XCTAssertEqual(shorterMarkers, plannerMarkers, "Tie-break order changed paragraph-separator blanks")
        }
    }

    private func separatorBlankRanges(
        renderer: MarkdownAttributeRenderer,
        document: ParsedMarkdown,
        orderedBlocks: [MarkdownBlock],
        source: String
    ) -> [NSRange] {
        let attributed = NSMutableAttributedString(string: source)
        renderer.applyParagraphSeparatorBlankStyles(
            to: attributed,
            document: document,
            orderedBlocks: orderedBlocks,
            source: source,
            restrictedTo: nil
        )
        var ranges: [NSRange] = []
        attributed.enumerateAttribute(
            NSAttributedString.Key("HiMarkdownParagraphSeparatorBlank"),
            in: NSRange(location: 0, length: attributed.length),
            options: []
        ) { value, range, _ in
            if value != nil { ranges.append(range) }
        }
        return ranges
    }

    func testParagraphSpacingReusesPipelineSourceOrderedBlocks() throws {
        let paragraphSpacing =
            try SwiftSourceProbe("Sources/MarkdownRender/MarkdownAttributeRenderer+ParagraphSpacing.swift")
        let blockStyles = try SwiftSourceProbe("Sources/MarkdownRender/MarkdownAttributeRenderer+BlockStyles.swift")
        let lazyEquationNumbers = try SwiftSourceProbe("Sources/MarkdownRender/MarkdownLazyEquationBlockNumbers.swift")
        let activeMathRanges =
            try SwiftSourceProbe("Sources/MarkdownRender/MarkdownAttributeRenderer+ActiveMathRanges.swift")
        let rendering = try SwiftSourceProbe("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Rendering.swift")

        // The whole-document re-sort on every render is gone; the neighbor probe
        // walks an injected source-ordered block list instead.
        XCTAssertFalse(paragraphSpacing.contains("document.blocks.sorted"))
        XCTAssertFalse(paragraphSpacing.contains("document.blocks.compactMap"))
        XCTAssertTrue(
            paragraphSpacing
                .contains(
                    "paragraphSpacingProtectedRanges(in: orderedBlocks, restrictedTo: restrictedTo, blockIndex: blockIndex)"
                )
        )
        XCTAssertTrue(
            paragraphSpacing
                .contains("if let restrictedTo, block.sourceRange.location > NSMaxRange(restrictedTo) { break }")
        )
        XCTAssertTrue(blockStyles.contains("MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)"))
        XCTAssertTrue(blockStyles.contains("tableGridPlan(blocks: orderedBlocks"))
        XCTAssertTrue(
            blockStyles
                .contains(
                    "let activeMathRanges = activeMathRanges(in: orderedBlocks, visibilityPolicy: visibilityPolicy)"
                )
        )
        XCTAssertTrue(
            activeMathRanges
                .contains("let probeLowerBound = visibilityPolicy.activeRanges.map(\\.location).min()")
        )
        XCTAssertTrue(activeMathRanges.contains("if block.sourceRange.location > probeUpperBound { break }"))
        XCTAssertTrue(blockStyles.contains("activeMathPreviewMap(blocks: orderedBlocks"))
        // Full renders keep parser block order, while restricted renders reuse
        // source ordering and stop once the local render window is passed.
        XCTAssertTrue(
            blockStyles
                .contains("let blocksForStyling = restrictedTo == nil ? document.blocks : orderedBlocks")
        )
        XCTAssertTrue(blockStyles.contains("block.sourceRange.location > NSMaxRange(restrictedTo)"))
        XCTAssertTrue(blockStyles.contains("sourceOrderedBlockIndex?.candidateIndices(touching: $0)"))
        // Equation numbering reuses the same ordered list and is built lazily,
        // so non-math renders and non-math restricted renders avoid this full
        // document pass entirely.
        XCTAssertTrue(
            blockStyles
                .contains("var equationNumbers = MarkdownLazyEquationBlockNumbers(blocks: orderedBlocks)")
        )
        XCTAssertTrue(blockStyles.contains("equationNumber: equationNumbers.number(for: block)"))
        XCTAssertTrue(lazyEquationNumbers.contains("mutating func number(for block: MarkdownBlock) -> Int"))
        XCTAssertTrue(
            lazyEquationNumbers
                .contains("numbersByLocation = MarkdownEquationLabels.numbersByBlockLocation(in: blocks)")
        )
        XCTAssertFalse(blockStyles.contains("document.blocks.filter { $0.kind == .mathBlock }"))
        // The pipeline hands the cached source-ordered reparse blocks to render().
        XCTAssertTrue(rendering.contains("sourceOrderedBlocks: resolution.reparseBlocks"))
    }

    func testParagraphSpacingSkipsProtectedIndexWhenRestrictedRenderHasNoBlankCandidates() throws {
        let paragraphSpacing =
            try SwiftSourceProbe("Sources/MarkdownRender/MarkdownAttributeRenderer+ParagraphSpacing.swift")
        guard let candidatesRange = paragraphSpacing.range(of: "let candidates = paragraphSeparatorBlankCandidates"),
              let emptyGuardRange = paragraphSpacing.range(of: "guard !candidates.isEmpty else"),
              let indexRange = paragraphSpacing.range(of: "MarkdownRangeOverlapIndex(protectedRanges)") else {
            XCTFail("Expected paragraph-spacing candidate guard and protected index construction")
            return
        }

        XCTAssertLessThan(candidatesRange.lowerBound, emptyGuardRange.lowerBound)
        XCTAssertLessThan(emptyGuardRange.lowerBound, indexRange.lowerBound)
        XCTAssertTrue(paragraphSpacing.contains("restrictedTo.map({ MarkdownRenderRange.intersects(blankRange, $0) })"))
        XCTAssertTrue(
            paragraphSpacing
                .contains(
                    "paragraphSpacingProtectedRanges(in: orderedBlocks, restrictedTo: restrictedTo, blockIndex: blockIndex)"
                )
        )
    }

    private static func performanceFixtureSource() -> String? {
        let url = sourceRoot().appendingPathComponent("Samples/showcase.md")
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private static func sourceRoot() -> URL {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }
}
