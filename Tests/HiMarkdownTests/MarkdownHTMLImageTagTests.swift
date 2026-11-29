import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownHTMLImageTagTests: XCTestCase {
    func testParsesSrcOnly() {
        let parsed = MarkdownHTMLImageTag.parse(#"<img src="a.png">"#)
        XCTAssertEqual(parsed?.src, "a.png")
        XCTAssertNil(parsed?.width)
        XCTAssertNil(parsed?.height)
    }

    func testParsesWidthHeightAndSingleQuotes() {
        let parsed = MarkdownHTMLImageTag.parse(#"<img src='b.png' width="200" height="100">"#)
        XCTAssertEqual(parsed?.src, "b.png")
        XCTAssertEqual(parsed?.width, 200)
        XCTAssertEqual(parsed?.height, 100)
    }

    func testWidthWithPxUnit() {
        XCTAssertEqual(MarkdownHTMLImageTag.parse(#"<img src="x" width="150px">"#)?.width, 150)
    }

    func testCaseInsensitiveAttributesAndLeadingWhitespace() {
        let parsed = MarkdownHTMLImageTag.parse("  <IMG SRC=\"c.png\" WIDTH=\"80\">")
        XCTAssertEqual(parsed?.src, "c.png")
        XCTAssertEqual(parsed?.width, 80)
    }

    func testRejectsMissingSrc() {
        XCTAssertNil(MarkdownHTMLImageTag.parse(#"<img width="200">"#))
    }

    func testRejectsNonLoneImg() {
        XCTAssertNil(MarkdownHTMLImageTag.parse(#"<img src="a"> trailing text"#))
        XCTAssertNil(MarkdownHTMLImageTag.parse(#"<p><img src="a"></p>"#))
    }

    func testRejectsNonImgTag() {
        XCTAssertNil(MarkdownHTMLImageTag.parse("<div>x</div>"))
    }

    func testHyphenatedAttributeDoesNotShadowRealWidth() {
        // `data-width` must not satisfy `width`; the real `width="200"` wins.
        let parsed = MarkdownHTMLImageTag.parse(#"<img data-width="5" src="a.png" width="200">"#)
        XCTAssertEqual(parsed?.src, "a.png")
        XCTAssertEqual(parsed?.width, 200)
    }

    func testOverlongDigitRunRejectedAsNonFinite() {
        // A >309-digit run overflows Double to +inf; the isFinite guard drops
        // it instead of letting inf flow into the image glyph's CGRect.
        let huge = String(repeating: "9", count: 320)
        XCTAssertNil(MarkdownHTMLImageTag.parse(#"<img src="a.png" width="\#(huge)">"#)?.width)
    }

    func testExponentAndSeparatorAreNotHonored() {
        // The leading-numeric-prefix scan stops at the first non-decimal
        // character, so `1e10` and `1_000` read as a literal 1, never their
        // expanded values.
        XCTAssertEqual(MarkdownHTMLImageTag.parse(#"<img src="a.png" width="1e10">"#)?.width, 1)
        XCTAssertEqual(MarkdownHTMLImageTag.parse(#"<img src="a.png" width="1_000">"#)?.width, 1)
    }
}
