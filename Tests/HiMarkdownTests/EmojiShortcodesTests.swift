import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EmojiShortcodesTests: XCTestCase {
    func testKnownShortcodeReturnsNonEmptyGlyph() {
        let glyph = EmojiShortcodes.emoji(for: "smile")
        XCTAssertNotNil(glyph)
        XCTAssertFalse(glyph?.isEmpty ?? true)
    }

    func testUppercaseIsNotMatchedDirectly() {
        // The documented contract: the caller lowercases before lookup.
        XCTAssertNil(EmojiShortcodes.emoji(for: "SMILE"))
        XCTAssertNotNil(EmojiShortcodes.emoji(for: "SMILE".lowercased()))
    }

    func testUnknownShortcodeReturnsNil() {
        XCTAssertNil(EmojiShortcodes.emoji(for: "definitely_not_an_emoji"))
    }

    func testAliasesMapToSameGlyph() {
        XCTAssertEqual(EmojiShortcodes.emoji(for: "+1"), EmojiShortcodes.emoji(for: "thumbsup"))
        XCTAssertEqual(EmojiShortcodes.emoji(for: "-1"), EmojiShortcodes.emoji(for: "thumbsdown"))
    }

    func testTableHasUsefulCoreSize() {
        XCTAssertGreaterThanOrEqual(EmojiShortcodes.all.count, 120)
    }
}
