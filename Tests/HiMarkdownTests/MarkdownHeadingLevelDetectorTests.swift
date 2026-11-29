import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown heading level detector")
struct MarkdownHeadingLevelDetectorTests {
    @Test("Paragraph line returns 0")
    func paragraphReturnsZero() {
        let text = "Just a paragraph."
        let level = MarkdownHeadingLevelDetector.currentLevel(
            text: text,
            selectedRange: NSRange(location: 3, length: 0)
        )
        #expect(level == 0)
    }

    @Test("ATX H1 returns 1")
    func atxH1ReturnsOne() {
        let text = "# Hello"
        let level = MarkdownHeadingLevelDetector.currentLevel(
            text: text,
            selectedRange: NSRange(location: 3, length: 0)
        )
        #expect(level == 1)
    }

    @Test("ATX H3 returns 3")
    func atxH3ReturnsThree() {
        let text = "### Hello"
        let level = MarkdownHeadingLevelDetector.currentLevel(
            text: text,
            selectedRange: NSRange(location: 5, length: 0)
        )
        #expect(level == 3)
    }

    @Test("Empty document returns 0")
    func emptyReturnsZero() {
        let level = MarkdownHeadingLevelDetector.currentLevel(
            text: "",
            selectedRange: NSRange(location: 0, length: 0)
        )
        #expect(level == 0)
    }

    @Test("Selection past document length returns 0")
    func pastEndReturnsZero() {
        let text = "# Hello"
        let level = MarkdownHeadingLevelDetector.currentLevel(
            text: text,
            selectedRange: NSRange(location: 9999, length: 0)
        )
        #expect(level == 0)
    }

    @Test("Setext H1 returns 1")
    func setextH1ReturnsOne() {
        let text = "Title\n====="
        let level = MarkdownHeadingLevelDetector.currentLevel(
            text: text,
            selectedRange: NSRange(location: 2, length: 0)
        )
        #expect(level == 1)
    }

    @Test("Setext H2 returns 2")
    func setextH2ReturnsTwo() {
        let text = "Title\n-----"
        let level = MarkdownHeadingLevelDetector.currentLevel(
            text: text,
            selectedRange: NSRange(location: 2, length: 0)
        )
        #expect(level == 2)
    }
}
