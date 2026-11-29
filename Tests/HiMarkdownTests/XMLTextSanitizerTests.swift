import XCTest
@testable import MarkdownExport
@testable import HiMarkdown
@testable import MarkdownRender

final class XMLTextSanitizerTests: XCTestCase {
    func testStripsXMLIllegalControlCharacters() {
        let input = "a\u{0000}b\u{0008}c\u{000B}d\u{000C}e\u{001F}f"
        XCTAssertEqual(XMLTextSanitizer.removingXMLIllegalControls(input), "abcdef")
    }

    func testKeepsTabNewlineCarriageReturnAndOrdinaryText() {
        let input = "line1\tcol\nline2\r\nUnicode é 漢 😀"
        XCTAssertEqual(XMLTextSanitizer.removingXMLIllegalControls(input), input)
    }

    func testReturnsSameStringWhenNothingToStrip() {
        let input = "nothing illegal here"
        XCTAssertEqual(XMLTextSanitizer.removingXMLIllegalControls(input), input)
    }

    func testStripsBMPNoncharactersFFFEAndFFFF() {
        // XML 1.0's Char production also forbids U+FFFE and U+FFFF; leaving them
        // in produces invalid document.xml / XHTML.
        let input = "a\u{FFFF}b\u{FFFE}c"
        XCTAssertEqual(XMLTextSanitizer.removingXMLIllegalControls(input), "abc")
    }

    func testKeepsSupplementaryPlaneNoncharacters() {
        // U+1FFFF is a noncharacter but is permitted by the Char production's
        // [#x10000-#x10FFFF] range, so it must pass through.
        let input = "x\u{1FFFF}y"
        XCTAssertEqual(XMLTextSanitizer.removingXMLIllegalControls(input), input)
    }

    func testDOCXEscapeDropsControlCharactersSoDocumentXMLStaysValid() {
        // The DOCX run-text escaper must drop XML-illegal controls; otherwise
        // document.xml is not well-formed and Word rejects the file as corrupt.
        let escaped = MarkdownDOCXExporter.docxEscapeText("before\u{000B}after\u{0008}")
        XCTAssertEqual(escaped, "beforeafter")
    }
}
