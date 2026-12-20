import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownAdjacentEmphasisRenderingTests: XCTestCase {
    func testAdjacentFormatsKeepTheirOwnTraitsAndConcealEveryDelimiter() throws {
        let source = "**bold***italic*"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let bold = try XCTUnwrap(rendered.attribute(.font, at: 2, effectiveRange: nil) as? NSFont)
        let italic = try XCTUnwrap(rendered.attribute(.font, at: 9, effectiveRange: nil) as? NSFont)

        XCTAssertFalse(bold.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertTrue(italic.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertGreaterThan(
            bold.fontDescriptor.object(forKey: .traits)
                .flatMap { ($0 as? [NSFontDescriptor.TraitKey: Any])?[.weight] as? CGFloat } ?? 0,
            0, "the bold span keeps its heavier weight"
        )
        for location in [0, 1, 6, 7, 8, 15] {
            let font = try XCTUnwrap(rendered.attribute(.font, at: location, effectiveRange: nil) as? NSFont)
            XCTAssertLessThan(font.pointSize, 1, "Unconcealed delimiter at \(location)")
        }
        XCTAssertEqual(Array(rendered.string.utf8), Array(source.utf8))
    }
}
