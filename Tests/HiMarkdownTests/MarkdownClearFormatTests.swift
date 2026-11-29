import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

@Suite("Markdown clear formatting")
struct MarkdownClearFormatTests {
    private func clear(_ text: String) -> String? {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return MarkdownClearFormatter.edit(text: text, selectedRange: range)?.replacementString
    }

    @Test("Strips bold markers")
    func stripsBold() {
        #expect(clear("**bold**") == "bold")
    }

    @Test("Strips italic markers")
    func stripsItalic() {
        #expect(clear("_italic_") == "italic")
    }

    @Test("Strips strikethrough markers")
    func stripsStrikethrough() {
        #expect(clear("~~strike~~") == "strike")
    }

    @Test("Strips inline code markers")
    func stripsCode() {
        #expect(clear("`code`") == "code")
    }

    @Test("Strips highlight markers")
    func stripsHighlight() {
        #expect(clear("==highlight==") == "highlight")
    }

    @Test("Strips link syntax preserving text")
    func stripsLink() {
        #expect(clear("[text](https://example.com)") == "text")
    }

    @Test("Strips image syntax preserving alt text")
    func stripsImage() {
        #expect(clear("![alt](image.png)") == "alt")
    }

    @Test("Strips HTML underline tags")
    func stripsHTMLUnderline() {
        #expect(clear("<u>x</u>") == "x")
    }

    @Test("Strips mixed inline markup in a line")
    func stripsMixedMarkup() {
        #expect(clear("Some **bold** and _italic_ text") == "Some bold and italic text")
    }

    @Test("Preserves block-level markup like headings")
    func preservesHeadingMarkup() {
        // No inline markup present → no edit produced, original text untouched.
        #expect(clear("# Heading") == nil)
    }

    @Test("Preserves list and blockquote markers but strips inline within")
    func preservesListAndBlockquote() {
        #expect(clear("- item") == nil)
        #expect(clear("> quoted") == nil)
        #expect(clear("- **bold** item") == "- bold item")
        #expect(clear("# Heading with **bold**") == "# Heading with bold")
    }

    @Test("Empty selection returns nil")
    func emptySelectionReturnsNil() {
        let text = "**bold**"
        let result = MarkdownClearFormatter.edit(
            text: text,
            selectedRange: NSRange(location: 0, length: 0)
        )
        #expect(result == nil)
    }

    @Test("No inline markup returns nil")
    func plainSelectionReturnsNil() {
        let text = "plain text"
        let result = MarkdownClearFormatter.edit(
            text: text,
            selectedRange: NSRange(location: 0, length: (text as NSString).length)
        )
        #expect(result == nil)
    }
}
