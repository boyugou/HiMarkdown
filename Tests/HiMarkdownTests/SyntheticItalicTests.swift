import AppKit
import XCTest
@testable import MarkdownRender

@MainActor
final class SyntheticItalicTests: XCTestCase {
    private func render(_ source: String, fontName: String? = nil) -> NSAttributedString {
        let settings = EditorRenderSettings(bodyFontSize: 16, lineHeightMultiple: 1.2, bodyFontName: fontName)
        return MarkdownAttributeRenderer(settings: settings).render(source, width: 600)
    }

    private func slanted(_ text: NSAttributedString) -> [String] {
        var parts: [String] = []
        text.enumerateAttribute(.obliqueness, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let value = value as? CGFloat,
               value > 0 { parts.append((text.string as NSString).substring(with: range)) }
        }
        return parts
    }

    func testEmphasisWithoutItalicLettersIsSlanted() {
        for word in ["强调", "強調する", "강조", "ไทย", "हिन्दी", "تأكيد", "עברית", "𠀀𠀁"] {
            XCTAssertEqual(slanted(render("前 *\(word)* 後")), [word])
            XCTAssertEqual(slanted(render("前 ***\(word)*** 後")), [word], "bold and italic")
            XCTAssertEqual(slanted(render("# 前 *\(word)* 後")), [word], "in a heading")
            XCTAssertEqual(slanted(render("**前 *\(word)* 後**")), [word], "inside strong text")
            XCTAssertEqual(slanted(render("前 **\(word)** 後 \(word)")), [], "only emphasis is slanted")
        }
    }

    func testItalicLettersAndPicturesAreNotSlantedAgain() {
        XCTAssertEqual(slanted(render("*italic déjà vu Ελληνικά Кириллица “quoted” 42*")), [])
        XCTAssertEqual(slanted(render("*happy 😀 👩🏽‍💻 🇨🇳 ❤️ day*")), [])
        XCTAssertEqual(slanted(render("*mixed 中文 and 日本語 text*")), ["中文", "日本語"])
        XCTAssertEqual(slanted(render("*好😀的*")), ["好", "的"])
    }

    func testBodyFontWithoutAnyItalicIsSlantedThroughout() throws {
        let family = "Songti SC"
        try XCTSkipIf(NSFontManager.shared.availableMembers(ofFontFamily: family) == nil, "\(family) is not installed")
        XCTAssertEqual(slanted(render("前 *强调 and English* 後", fontName: family)), ["*强调 and English*"])
    }

    func testCaptionIsSlanted() {
        let source = "<figure>\n<img src=\"a.png\">\n<figcaption>图片说明 caption</figcaption>\n</figure>"
        XCTAssertEqual(slanted(render(source)), ["图片说明"])
    }

    func testTableDrawsEmphasisDifferently() throws {
        func image(_ cell: String) throws -> Data {
            let text = render("| 列 |\n| --- |\n| \(cell) |")
            var glyph: MarkdownBlockImageGlyph?
            text.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: NSRange(
                location: 0,
                length: text.length
            )) { value, _, _ in
                glyph = glyph ?? value as? MarkdownBlockImageGlyph
            }
            return try XCTUnwrap(glyph?.image?.tiffRepresentation)
        }
        XCTAssertNotEqual(try image("*强调*"), try image("强调"))
    }
}
