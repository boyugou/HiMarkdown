import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Ordered-list numbers must left-align under their right-aligned column. The
/// body font's proportional figures draw `1` narrower than `2`/`9`, which used
/// to shift each marker's left edge (`1.` read as offset right of `2.`/`3.`).
/// Tabular (monospaced) figures make every same-digit-count marker measure
/// identically, so the right-align lands all left edges at the same x.
final class MarkdownOrderedMarkerAlignmentTests: XCTestCase {
    func testTabularMarkerWidthsAreEqualAcrossDigits() {
        let renderer = MarkdownAttributeRenderer()
        let w1 = renderer.orderedMarkerWidth("1. ")
        let w2 = renderer.orderedMarkerWidth("2. ")
        let w9 = renderer.orderedMarkerWidth("9. ")
        XCTAssertEqual(w1, w2, accuracy: 0.01, "1. and 2. must measure identically with tabular figures")
        XCTAssertEqual(w1, w9, accuracy: 0.01, "1. and 9. must measure identically with tabular figures")
    }

    func testOrderedMarkersShareTheSameFirstLineIndent() {
        let source = "1. one\n2. two\n9. nine\nPlain"
        let ns = source as NSString
        let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
        func firstLineIndent(at marker: String) -> CGFloat? {
            let style = rendered.attribute(
                .paragraphStyle,
                at: ns.range(of: marker).location,
                effectiveRange: nil
            ) as? NSParagraphStyle
            return style?.firstLineHeadIndent
        }
        guard let i1 = firstLineIndent(at: "1."),
              let i2 = firstLineIndent(at: "2."),
              let i9 = firstLineIndent(at: "9.") else {
            return XCTFail("expected ordered-list paragraph styles")
        }
        XCTAssertEqual(i1, i2, accuracy: 0.01, "1. and 2. markers must left-align")
        XCTAssertEqual(i1, i9, accuracy: 0.01, "1. and 9. markers must left-align")
    }

    func testMarkerGlyphsCarryATabularDigitFont() {
        let source = "1. one\nPlain"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800, activeRanges: [])
        let markerFont = rendered.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        // A monospaced-digit system font advances `1` and `8` identically.
        let one = ("1" as NSString).size(withAttributes: [.font: markerFont as Any]).width
        let eight = ("8" as NSString).size(withAttributes: [.font: markerFont as Any]).width
        XCTAssertEqual(one, eight, accuracy: 0.01, "marker digits must be tabular (equal advance)")
    }
}
