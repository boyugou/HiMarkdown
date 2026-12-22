import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The layout-manager delegate must strip the spelling underline for characters
/// inside code/math and leave prose marks untouched. This is the reliable hook
/// for the continuous checker, which bypasses the result filter.
@MainActor
final class MarkdownSpellCheckLayoutDelegateTests: XCTestCase {
    func testSpellingStateStrippedInMathKeptInProse() {
        let source = "Prose misspeled here.\n\n$$\n\\int_{-\\infty}\n$$"
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 800, height: 400))
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)

        let delegate = container.spellCheckLayoutDelegate
        let layoutManager = try! XCTUnwrap(container.textView.layoutManager)
        let attrs: [NSAttributedString.Key: Any] = [.spellingState: NSAttributedString.SpellingState.spelling.rawValue]
        let ns = source as NSString

        let mathIndex = ns.range(of: "infty").location
        let mathResult = delegate.layoutManager(
            layoutManager, shouldUseTemporaryAttributes: attrs,
            forDrawingToScreen: true, atCharacterIndex: mathIndex, effectiveRange: nil
        )
        XCTAssertNil(mathResult?[.spellingState], "spelling underline must be suppressed inside math")

        let proseIndex = ns.range(of: "misspeled").location
        let proseResult = delegate.layoutManager(
            layoutManager, shouldUseTemporaryAttributes: attrs,
            forDrawingToScreen: true, atCharacterIndex: proseIndex, effectiveRange: nil
        )
        XCTAssertNotNil(proseResult?[.spellingState], "spelling underline must remain in prose")
    }

    func testInlineImagePreviewGrowsItsLineFragment() throws {
        // A line carrying a tall inline-image preview must grow its line fragment
        // to fit the image, so the image doesn't overflow onto the line below.
        let delegate = MarkdownSpellCheckLayoutDelegate()
        let imageHeight: CGFloat = 120

        func lineHeight(withImage: Bool) -> CGFloat {
            let storage = NSTextStorage(attributedString: NSAttributedString(
                string: "ab", attributes: [.font: NSFont.systemFont(ofSize: 13)]
            ))
            if withImage {
                let preview = MarkdownImagePreview(
                    image: NSImage(size: NSSize(width: 240, height: imageHeight)),
                    bounds: CGRect(x: 0, y: -4, width: 240, height: imageHeight)
                )
                storage.addAttribute(.hiMarkdownImagePreview, value: preview, range: NSRange(location: 0, length: 1))
            }
            let layoutManager = NSLayoutManager()
            layoutManager.delegate = delegate
            let container = NSTextContainer(size: NSSize(width: 600, height: 100_000))
            container.lineFragmentPadding = 0
            layoutManager.addTextContainer(container)
            storage.addLayoutManager(layoutManager)
            layoutManager.ensureLayout(for: container)
            return layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).height
        }

        XCTAssertGreaterThanOrEqual(
            lineHeight(withImage: true),
            imageHeight,
            "the inline image's line fragment grows to fit the image"
        )
        XCTAssertLessThan(
            lineHeight(withImage: false),
            imageHeight,
            "a plain text line is unaffected by the delegate"
        )
    }

    func testInlineImageGlyphGrowsItsLineFragment() throws {
        // A line carrying a tall inline-image GLYPH (inline math / emoji / ruby —
        // the kern-only carrier path) must grow its line fragment so a tall
        // expression (e.g. an inline fraction) does not overlap its neighbours.
        let delegate = MarkdownSpellCheckLayoutDelegate()
        let glyphHeight: CGFloat = 96

        func lineHeight(withGlyph: Bool) -> CGFloat {
            let storage = NSTextStorage(attributedString: NSAttributedString(
                string: "ab", attributes: [.font: NSFont.systemFont(ofSize: 13)]
            ))
            if withGlyph {
                // baselineOffset is the content descent below the baseline (stored
                // negative), so most of the height is ascent above the baseline.
                let glyph = MarkdownInlineImageGlyph(
                    artwork: .image(NSImage(size: NSSize(width: 60, height: glyphHeight))),
                    drawSize: CGSize(width: 60, height: glyphHeight),
                    baselineOffset: -12
                )
                storage.addAttribute(.hiMarkdownInlineImageGlyph, value: glyph, range: NSRange(location: 0, length: 1))
            }
            let layoutManager = NSLayoutManager()
            layoutManager.delegate = delegate
            let container = NSTextContainer(size: NSSize(width: 600, height: 100_000))
            container.lineFragmentPadding = 0
            layoutManager.addTextContainer(container)
            storage.addLayoutManager(layoutManager)
            layoutManager.ensureLayout(for: container)
            return layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).height
        }

        // ascent (height + baselineOffset = 84) + descent (-baselineOffset = 12) = 96.
        XCTAssertGreaterThanOrEqual(
            lineHeight(withGlyph: true),
            glyphHeight,
            "the inline-glyph line fragment grows to seat the tall glyph"
        )
        XCTAssertLessThan(
            lineHeight(withGlyph: false),
            glyphHeight,
            "a plain text line is unaffected by the delegate"
        )
    }
}
