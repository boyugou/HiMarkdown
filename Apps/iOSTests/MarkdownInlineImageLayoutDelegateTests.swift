import MarkdownRender
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Pins the inline-image line-height hook: a display line hosting a
/// taller-than-text inline glyph (e.g. an inline math fraction) grows to seat
/// the glyph, while an ordinary neighbouring line keeps the prose rhythm — the
/// fix for tall inline math overlapping the lines above and below it.
final class MarkdownInlineImageLayoutDelegateTests: XCTestCase {
    private func makeStack(
        text: String
    ) -> (NSTextStorage, NSLayoutManager, NSTextContainer, MarkdownInlineImageLayoutDelegate) {
        let storage = NSTextStorage(string: text)
        let layoutManager = NSLayoutManager()
        let delegate = MarkdownInlineImageLayoutDelegate()
        layoutManager.delegate = delegate
        let container = NSTextContainer(size: CGSize(width: 2000, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        storage.addAttribute(
            .font,
            value: UIFont.systemFont(ofSize: 17),
            range: NSRange(location: 0, length: storage.length)
        )
        return (storage, layoutManager, container, delegate)
    }

    private func tallGlyph(height: CGFloat, baselineOffset: CGFloat = 0) -> MarkdownInlineImageGlyph {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 10, height: height))
        let image = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 10, height: height))
        }
        return MarkdownInlineImageGlyph(
            image: image,
            drawSize: CGSize(width: 10, height: height),
            baselineOffset: baselineOffset
        )
    }

    func testTallInlineGlyphGrowsOnlyItsLine() {
        let (storage, layoutManager, container, delegate) = makeStack(text: "first\nsecond")
        _ = delegate // retained
        // A tall glyph on the first line.
        storage.addAttribute(
            .hiMarkdownInlineImageGlyph,
            value: tallGlyph(height: 90),
            range: NSRange(location: 0, length: 1)
        )
        layoutManager.ensureLayout(for: container)

        let firstLine = layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let secondGlyph = layoutManager.glyphIndexForCharacter(at: 6) // 's' of "second"
        let secondLine = layoutManager.lineFragmentRect(forGlyphAt: secondGlyph, effectiveRange: nil)

        XCTAssertGreaterThanOrEqual(firstLine.height, 90, "the line hosting the tall glyph should grow to fit it")
        XCTAssertLessThan(secondLine.height, 40, "an ordinary line keeps the prose line height")
    }

    func testNegativeBaselineOffsetAddsHeadroom() {
        // A glyph riding above the baseline (negative baselineOffset) needs more
        // than its raw height so its top clears the line above.
        let (storage, layoutManager, container, delegate) = makeStack(text: "x")
        _ = delegate
        storage.addAttribute(
            .hiMarkdownInlineImageGlyph,
            value: tallGlyph(height: 60, baselineOffset: -12),
            range: NSRange(location: 0, length: 1)
        )
        layoutManager.ensureLayout(for: container)
        let line = layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        XCTAssertGreaterThanOrEqual(line.height, 72, "height should be drawSize.height - baselineOffset")
    }

    func testShortInlineGlyphLeavesLineHeightAlone() {
        let (storage, layoutManager, container, delegate) = makeStack(text: "x")
        _ = delegate
        // A glyph no taller than the prose line must not grow the line.
        storage.addAttribute(
            .hiMarkdownInlineImageGlyph,
            value: tallGlyph(height: 12),
            range: NSRange(location: 0, length: 1)
        )
        layoutManager.ensureLayout(for: container)
        let line = layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        XCTAssertLessThan(line.height, 40, "a short glyph leaves the prose line height unchanged")
    }
}
