import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown line navigation")
struct MarkdownLineNavigationTests {
    @Test("Returns the start of the requested one-based line")
    func returnsStartOfRequestedLine() throws {
        let range = try #require(MarkdownLineNavigator.range(
            forOneBasedLine: 3,
            in: "Alpha\nBeta\nGamma\nDelta"
        ))

        #expect(range == NSRange(location: 11, length: 5))
    }

    @Test("Handles CRLF line endings")
    func handlesCRLFLineEndings() throws {
        let range = try #require(MarkdownLineNavigator.range(
            forOneBasedLine: 2,
            in: "Alpha\r\nBeta\r\nGamma"
        ))

        #expect(range == NSRange(location: 7, length: 4))
    }

    @Test("Clamps beyond the last line to the last line")
    func clampsBeyondLastLine() throws {
        let range = try #require(MarkdownLineNavigator.range(
            forOneBasedLine: 99,
            in: "Alpha\nBeta"
        ))

        #expect(range == NSRange(location: 6, length: 4))
    }

    @Test("Resolves the one-based line containing a caret location")
    func resolvesLineNumberForCaretLocation() {
        let text = "Alpha\nBeta\nGamma"

        #expect(MarkdownLineNavigator.oneBasedLineNumber(containing: 0, in: text) == 1)
        #expect(MarkdownLineNavigator.oneBasedLineNumber(containing: 6, in: text) == 2)
        #expect(MarkdownLineNavigator.oneBasedLineNumber(containing: 14, in: text) == 3)
    }

    @Test("Clamps caret location before resolving current line")
    func clampsCaretLocationBeforeResolvingLineNumber() {
        let text = "Alpha\nBeta"

        #expect(MarkdownLineNavigator.oneBasedLineNumber(containing: -10, in: text) == 1)
        #expect(MarkdownLineNavigator.oneBasedLineNumber(containing: 999, in: text) == 2)
        #expect(MarkdownLineNavigator.oneBasedLineNumber(containing: 4, in: "") == 1)
    }

    @Test("Treats trailing empty line as a navigable current line")
    func treatsTrailingEmptyLineAsNavigableCurrentLine() {
        #expect(MarkdownLineNavigator.oneBasedLineNumber(containing: 6, in: "Alpha\n") == 2)
    }

    @Test("Rejects zero and negative line numbers")
    func rejectsNonPositiveLineNumbers() {
        #expect(MarkdownLineNavigator.range(forOneBasedLine: 0, in: "Alpha") == nil)
        #expect(MarkdownLineNavigator.range(forOneBasedLine: -1, in: "Alpha") == nil)
    }
}
