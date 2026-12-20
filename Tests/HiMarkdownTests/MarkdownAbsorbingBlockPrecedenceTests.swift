import MarkdownCore
import XCTest

/// A front matter block, fenced code, display math, an HTML comment, and a raw HTML block each
/// absorb every line between their opener and closer. The first opener wins: a line that would
/// open another kind inside an open block is content, so these blocks never overlap and never
/// cut each other short.
final class MarkdownAbsorbingBlockPrecedenceTests: XCTestCase {
    private func containers(_ source: String) -> [String] {
        MarkdownParser().parse(source).blocks
            .filter { block in
                switch block.kind {
                case .frontMatter, .htmlComment, .htmlBlock, .fencedCodeBlock, .mathBlock: true
                default: false
                }
            }
            .sorted { $0.sourceRange.location < $1.sourceRange.location }
            .map { block in
                let kind: String
                switch block.kind {
                case .frontMatter: kind = "frontMatter"
                case .htmlComment: kind = "comment"
                case .htmlBlock: kind = "html"
                case .fencedCodeBlock: kind = "fence"
                case .mathBlock: kind = "math"
                default: kind = "?"
                }
                return "\(kind)@\(block.sourceRange.location),\(block.sourceRange.length)"
            }
    }

    private func range(of text: String, in source: String) -> NSRange { (source as NSString).range(of: text) }

    func testACommentCanWrapAClosedFence() {
        let source = "<!--\nhidden\n```\ncode\n```\n-->\nafter\n"
        let comment = (source as NSString).range(of: "<!--\nhidden\n```\ncode\n```\n-->")
        XCTAssertEqual(containers(source), ["comment@0,\(comment.length)"])
    }

    func testAFenceCanWrapAComment() {
        let source = "```\n<!--\nnot a comment\n-->\n```\nafter\n"
        let fence = (source as NSString).range(of: "```\n<!--\nnot a comment\n-->\n```")
        XCTAssertEqual(containers(source), ["fence@0,\(fence.length)"])
    }

    func testAnUnterminatedMathBlockAbsorbsALaterFence() {
        let source = "$$\nx\n\n```\ncode\n```\nafter\n"
        let blocks = containers(source)
        XCTAssertEqual(blocks.count, 1, "the fence below an unclosed $$ is math content: \(blocks)")
        XCTAssertTrue(blocks.first?.hasPrefix("math@0,") == true)
    }

    func testAFenceAboveMathAbsorbsTheMath() {
        let source = "```\ntext\n\n$$\nx\n$$\n\nafter\n"
        XCTAssertEqual(containers(source).count, 1)
        XCTAssertTrue(containers(source).first?.hasPrefix("fence@0,") == true)
    }

    func testAMathBlockCanWrapAClosedFence() {
        let source = "$$\nx\n```\ny\n```\n$$\nafter\n"
        let math = (source as NSString).range(of: "$$\nx\n```\ny\n```\n$$")
        XCTAssertEqual(containers(source), ["math@0,\(math.length)"])
    }

    func testAMathBlockClosesAtTheFirstBareFenceEvenIfAFenceOpenedInsideIt() {
        // The fence opener inside the math block is content, so the later `$$` closes the math
        // block rather than being swallowed by an unterminated fence.
        let source = "$$\nx\n```\ny\n$$\nafter\n"
        let math = (source as NSString).range(of: "$$\nx\n```\ny\n$$")
        XCTAssertEqual(containers(source), ["math@0,\(math.length)"])
    }

    func testFrontMatterIsNotCutByAFenceInside() {
        let source = "---\ntitle: t\n```\nx: 1\n---\n\nBody\n"
        let blocks = containers(source)
        XCTAssertEqual(blocks.count, 1, "\(blocks)")
        XCTAssertTrue(blocks.first?.hasPrefix("frontMatter@0,") == true)
    }

    func testARawHTMLBlockEndsAtItsBlankLineWhateverItContains() {
        let source = "<div>\n```\ncode\n</div>\n\nafter\n"
        let html = (source as NSString).range(of: "<div>\n```\ncode\n</div>")
        XCTAssertEqual(containers(source), ["html@0,\(html.length)"])
    }

    func testAbsorbingBlocksNeverOverlapInRandomDocuments() {
        let fragments = [
            "```", "```swift", "~~~", "$$", "$$ x $$", "<!--", "-->", "<!-- c -->", "<div>", "</div>", "---", "+++",
            "title: t", "text", "", "**bold**", "- item", "> quote", "| a | b |", "|---|---|", "    code", "1. one"
        ]
        var state: UInt64 = 0xC0FFEE
        func next() -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int(state >> 33)
        }
        for round in 0..<4000 {
            let lines = (0..<(3 + next() % 14)).map { _ in fragments[next() % fragments.count] }
            let source = lines.joined(separator: "\n") + "\n"
            let ranges = MarkdownParser().parse(source).blocks.compactMap { block -> (String, NSRange)? in
                switch block.kind {
                case .frontMatter, .htmlComment, .htmlBlock, .fencedCodeBlock, .mathBlock: (
                        "\(block.kind)",
                        block.sourceRange
                    )
                default: nil
                }
            }.sorted { $0.1.location < $1.1.location }
            for (index, current) in ranges.enumerated() {
                for other in ranges[(index + 1)...] where NSIntersectionRange(current.1, other.1).length > 0 {
                    XCTFail(
                        "round \(round): \(current.0) \(current.1) overlaps \(other.0) \(other.1) in \(source.debugDescription)"
                    )
                    return
                }
            }
        }
    }
}
