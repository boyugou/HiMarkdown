import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownMathBlockParsingTests: XCTestCase {
    func testParsesMultiLineMathBlock() {
        let source = "$$\n\\int_0^1 x\\,dx = \\frac{1}{2}\n$$"
        let document = MarkdownParser().parse(source)

        let mathBlocks = document.blocks.filter { $0.kind == .mathBlock }
        XCTAssertEqual(mathBlocks.count, 1)
        let block = mathBlocks[0]
        XCTAssertEqual(block.sourceRange, NSRange(location: 0, length: (source as NSString).length))
        let contentText = (source as NSString).substring(with: block.contentRange)
        XCTAssertEqual(contentText, "\\int_0^1 x\\,dx = \\frac{1}{2}")
    }

    func testProseLineStartingWithDoubleDollarIsNotAMathBlock() {
        // A `$$`-prefixed prose line must NOT open an unterminated math block that
        // swallows the rest of the document.
        let source = "Intro paragraph.\n\n$$ saved the file to disk\n\nMore prose here."
        let document = MarkdownParser().parse(source)

        XCTAssertTrue(
            document.blocks.filter { $0.kind == .mathBlock }.isEmpty,
            "no math block should form from a prose `$$` line"
        )
        XCTAssertTrue(source.contains("More prose here."))
    }

    func testRealMathBlockStillParsesAfterProseDoubleDollar() {
        let source = "A note line\n\n$$\nE = mc^2\n$$"
        let document = MarkdownParser().parse(source)
        let mathBlocks = document.blocks.filter { $0.kind == .mathBlock }
        XCTAssertEqual(mathBlocks.count, 1, "the genuine fenced `$$` block still parses")
        XCTAssertEqual((source as NSString).substring(with: mathBlocks[0].contentRange), "E = mc^2")
    }

    func testParsesSingleLineMathBlock() {
        let source = "$$ x^2 + y^2 = z^2 $$"
        let document = MarkdownParser().parse(source)

        let mathBlocks = document.blocks.filter { $0.kind == .mathBlock }
        XCTAssertEqual(mathBlocks.count, 1)
        let block = mathBlocks[0]
        XCTAssertEqual(block.sourceRange, NSRange(location: 0, length: (source as NSString).length))
        let contentText = (source as NSString).substring(with: block.contentRange)
        XCTAssertEqual(contentText, " x^2 + y^2 = z^2 ")
        XCTAssertEqual(block.markupRange, NSRange(location: 0, length: 2))
        XCTAssertEqual(block.trailingMarkupRange, NSRange(location: (source as NSString).length - 2, length: 2))
    }

    func testHandlesUnclosedMathBlockGracefully() {
        let source = "$$\nE = mc^2\n"
        let document = MarkdownParser().parse(source)

        let mathBlocks = document.blocks.filter { $0.kind == .mathBlock }
        XCTAssertEqual(mathBlocks.count, 1)
        let block = mathBlocks[0]
        XCTAssertNil(block.trailingMarkupRange)
        let contentText = (source as NSString).substring(with: block.contentRange)
        XCTAssertTrue(contentText.contains("E = mc^2"))
    }

    func testSingleLineMathInsideAnUnclosedBlockIsItsContent() {
        // A complete `$$x$$` line is never the closing fence of an open block above, so
        // the block stays unclosed; the first opener wins, so the line is that block's
        // content rather than a second block nested inside it.
        let source = "$$\na\n$$b$$\n"
        let document = MarkdownParser().parse(source)
        let ns = source as NSString

        let mathBlocks = document.blocks.filter { $0.kind == .mathBlock }
        XCTAssertEqual(mathBlocks.count, 1)
        XCTAssertNil(mathBlocks[0].trailingMarkupRange, "the bare $$ block stays unclosed")
        XCTAssertTrue(ns.substring(with: mathBlocks[0].contentRange).contains("$$b$$"))
    }

    func testMathDelimitersInsideFencedCodeStayCode() {
        let source = "```\n$$\nx = 1\n$$\n```"
        let document = MarkdownParser().parse(source)

        XCTAssertFalse(document.blocks.contains { $0.kind == .mathBlock })
        XCTAssertTrue(document.blocks.contains {
            if case .fencedCodeBlock = $0.kind { return true } else { return false }
        })
    }

    func testSpansAreExcludedInsideMathBlock() {
        let source = "$$\na_*b*_c \\foo `bar`\n$$"
        let document = MarkdownParser().parse(source)

        XCTAssertTrue(document.blocks.contains { $0.kind == .mathBlock })
        XCTAssertTrue(
            document.spans.isEmpty,
            "no inline spans should be parsed inside math block, got \(document.spans)"
        )
    }

    func testAbsorbingBlocksAreAssembledInOnePassWithoutRangeScans() throws {
        let absorbing = try readSourceFile("Sources/MarkdownCore/MarkdownParser+AbsorbingBlocks.swift")
        let blockParsing = try readSourceFile("Sources/MarkdownCore/MarkdownParser+BlockParsing.swift")

        XCTAssertTrue(blockParsing.contains("parseAbsorbingBlocks(from: lineBlocks, source: source)"))
        XCTAssertFalse(absorbing.contains("intersectsAnyExcludedRange"))
        XCTAssertFalse(absorbing.contains("excludedRanges"))
        XCTAssertFalse(blockParsing.contains("func intersectsAnyExcludedRange"))
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}
