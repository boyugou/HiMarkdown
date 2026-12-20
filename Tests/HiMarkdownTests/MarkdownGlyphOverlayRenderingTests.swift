import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Verifies that rendered-glyph features (bullet, checkbox, table grid,
/// block math, mermaid, emoji, inline math, alert icon) emit custom overlay
/// attributes that SURVIVE into a TextKit 2 `NSTextContentStorage` and lay
/// out with non-zero geometry.
///
/// This is the regression guard for the class of bug where `.attachment`
/// attributes were silently stripped by `NSTextContentStorage` (TextKit 2
/// drops attachments set on non-U+FFFC characters), so tables / bullets /
/// checkboxes rendered as blank space in the editor even though the rendered
/// attributed string "looked correct" when inspected directly.
final class MarkdownGlyphOverlayRenderingTests: XCTestCase {
    /// Push the rendered string through the same TK2 store the editor uses and
    /// read the attribute back out — the step that previously lost attachments.
    private func roundTripThroughTK2(_ attributed: NSAttributedString) -> NSTextContentStorage {
        let contentStorage = NSTextContentStorage()
        let layoutManager = NSTextLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 700, height: 100_000))
        container.lineFragmentPadding = 0
        contentStorage.addTextLayoutManager(layoutManager)
        layoutManager.textContainer = container
        contentStorage.textStorage?.setAttributedString(attributed)
        return contentStorage
    }

    private func attribute(_ key: NSAttributedString.Key, at location: Int, in storage: NSTextContentStorage) -> Any? {
        storage.textStorage?.attribute(key, at: location, effectiveRange: nil)
    }

    func testBulletGlyphSurvivesTK2() {
        let source = "- item\nplain"
        let plain = (source as NSString).range(of: "plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: plain, length: 0)]
        )
        let storage = roundTripThroughTK2(rendered)
        XCTAssertTrue(
            attribute(.hiMarkdownBulletGlyph, at: 0, in: storage) is MarkdownBulletGlyph,
            "bullet glyph attribute was stripped by NSTextContentStorage"
        )
    }

    func testCheckboxGlyphSurvivesTK2() {
        let source = "- [ ] task\nplain"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let storage = roundTripThroughTK2(rendered)
        let markerLocation = (source as NSString).range(of: "[ ]").location
        XCTAssertTrue(
            attribute(.hiMarkdownCheckboxGlyph, at: markerLocation, in: storage) is MarkdownCheckboxGlyph,
            "checkbox glyph attribute was stripped by NSTextContentStorage"
        )
    }

    func testTableBlockImageGlyphSurvivesTK2() {
        let source = """
        | h1 | h2 |
        |---|---|
        | a | b |
        plain
        """
        let plain = (source as NSString).range(of: "plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: plain, length: 0)]
        )
        let storage = roundTripThroughTK2(rendered)
        // The grid carrier is the header row's first character (location 0).
        let glyph = attribute(.hiMarkdownBlockImageGlyph, at: 0, in: storage) as? MarkdownBlockImageGlyph
        XCTAssertNotNil(glyph, "table block-image glyph attribute missing or stripped")
        XCTAssertGreaterThan(glyph?.drawSize.height ?? 0, 10, "table image height implausibly small")
    }

    @MainActor
    func testDisplayMathBlockImageGlyphDrawsInTextView() throws {
        let source = """
        ## Math

        Inline math $E = mc^2$ within a sentence, and a display block:

        $$
        \\int_{-\\infty}^{\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
        $$

        ## Blockquote
        """
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        container.layoutSubtreeIfNeeded()
        container.updateText(source)
        let ns = source as NSString
        container.textView.setSelectedRange(NSRange(location: ns.range(of: "Blockquote").location, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        container.layoutSubtreeIfNeeded()

        let storage = try XCTUnwrap(container.textView.textStorage)
        let bodyRange = ns.range(of: "\\int")
        let glyph = try XCTUnwrap(storage.attribute(
            .hiMarkdownBlockImageGlyph,
            at: bodyRange.location,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph)
        let bodyColor = storage.attribute(.foregroundColor, at: bodyRange.location + 1, effectiveRange: nil) as? NSColor
        XCTAssertEqual(bodyColor, NSColor.clear)

        let bitmapSize = NSSize(width: 900, height: 520)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(bitmapSize.width),
            pixelsHigh: Int(bitmapSize.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.clear.setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: bitmapSize)).fill()
        container.textView.drawBlockImageGlyphs(in: NSRect(origin: .zero, size: bitmapSize))
        NSGraphicsContext.restoreGraphicsState()

        var paintedPixels = 0
        for y in 0..<Int(bitmapSize.height) {
            for x in 0..<Int(bitmapSize.width) where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
                paintedPixels += 1
            }
        }
        XCTAssertGreaterThan(
            paintedPixels,
            Int(glyph.drawSize.width * glyph.drawSize.height * 0.005),
            "display math overlay did not paint visible pixels"
        )
    }

    func testEmojiInlineGlyphSurvivesTK2() {
        let source = "hi :smile: there"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let storage = roundTripThroughTK2(rendered)
        let colon = (source as NSString).range(of: ":smile:").location
        XCTAssertTrue(
            attribute(.hiMarkdownInlineImageGlyph, at: colon, in: storage) is MarkdownInlineImageGlyph,
            "emoji inline glyph attribute was stripped"
        )
    }

    func testRubyInlineGlyphSurvivesTK2() {
        let source = "read <ruby>漢<rt>かん</rt></ruby> there"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let storage = roundTripThroughTK2(rendered)
        let carrier = (source as NSString).range(of: "<ruby>").location
        XCTAssertTrue(
            attribute(.hiMarkdownInlineImageGlyph, at: carrier, in: storage) is MarkdownInlineImageGlyph,
            "ruby inline glyph attribute was stripped"
        )
    }

    func testRevealedRubyKeepsLiteralSourceVisible() {
        // With the caret inside the span the markup reveals; no glyph is painted
        // and the literal `<ruby>…` source must stay non-clear so it is editable.
        let source = "read <ruby>漢<rt>かん</rt></ruby> there"
        let ns = source as NSString
        let caret = ns.range(of: "漢").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        let carrier = ns.range(of: "<ruby>").location
        XCTAssertNil(
            rendered.attribute(.hiMarkdownInlineImageGlyph, at: carrier, effectiveRange: nil),
            "revealed ruby should not paint a glyph"
        )
    }

    func testGroupRubyWithMultiCharacterBaseRenders() {
        // The showcase uses group ruby — a multi-character base with one reading,
        // `<ruby>漢字<rt>かんじ</rt></ruby>` — which must render as a furigana glyph,
        // not fall through to raw tag text. (Per-character mono ruby with several
        // `<rt>` groups is not supported and would show raw.)
        let source = "read <ruby>漢字<rt>かんじ</rt></ruby> there"
        let rendered = MarkdownAttributeRenderer().render(source, width: 700)
        let storage = roundTripThroughTK2(rendered)
        let carrier = (source as NSString).range(of: "<ruby>").location
        XCTAssertTrue(
            attribute(.hiMarkdownInlineImageGlyph, at: carrier, in: storage) is MarkdownInlineImageGlyph,
            "group ruby with a multi-character base should render a furigana glyph"
        )
    }

    func testConcealedTableHasNoVisibleRowText() {
        // After concealment, every table source character past the carrier must
        // be clear — otherwise raw row text smears over the grid image.
        let source = """
        | h1 | h2 |
        |---|---|
        | aaa | bbb |
        plain
        """
        let ns = source as NSString
        let plain = ns.range(of: "plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: plain, length: 0)]
        )
        let tableEnd = ns.range(of: "| aaa | bbb |").location + ns.range(of: "| aaa | bbb |").length
        var nonClear = 0
        rendered.enumerateAttribute(.foregroundColor, in: NSRange(location: 1, length: tableEnd - 1)) { value, _, _ in
            if let color = value as? NSColor, color != .clear { nonClear += 1 }
        }
        XCTAssertEqual(nonClear, 0, "concealed table rows have visible (non-clear) text that would smear over the grid")
    }
}
