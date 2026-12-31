import AppKit
import PlatformKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The colors behind highlights, inline code and keys sit around the words, wherever these stand.
@MainActor
final class MarkdownTextFillTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows = []
    }

    private func layOut(_ source: String, lineHeight: Double = 1.25) throws -> MarkdownTextView {
        overridePreference(EditorPreferences.lineHeightKey, with: lineHeight)
        let editor = makeMarkdownTextViewFocusedEditor(size: NSSize(width: 620, height: 700))
        windows.append(editor.window)
        editor.window.contentView?.layoutSubtreeIfNeeded()
        editor.container.updateText(source)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let view = editor.container.textView
        view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))
        return view
    }

    private func fills(_ key: NSAttributedString.Key, in view: MarkdownTextView) throws -> [CGRect] {
        let storage = try XCTUnwrap(view.textStorage), manager = try XCTUnwrap(view.layoutManager)
        let container = try XCTUnwrap(view.textContainer)
        var fills: [CGRect] = []
        storage.enumerateAttribute(key, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if value != nil { fills += manager.textFills(behind: range, in: container) }
        }
        return fills
    }

    /// The top of a capital letter and the baseline of the line that holds `word`.
    private func capitals(of word: String, in view: MarkdownTextView) throws -> (top: CGFloat, baseline: CGFloat) {
        let manager = try XCTUnwrap(view.layoutManager), storage = try XCTUnwrap(view.textStorage)
        let index = (view.string as NSString).range(of: word).location
        let glyph = manager.glyphIndexForCharacter(at: index)
        let baseline = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
            + manager.location(forGlyphAt: glyph).y
        let font = try XCTUnwrap(storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont)
        return (baseline - font.capHeight, baseline)
    }

    func testTheWordsStandInTheMiddleOfTheirColor() throws {
        for (source, key) in [
            ("Some ==Marked== text.", NSAttributedString.Key.hiMarkdownHighlight),
            ("Some <mark>Marked</mark> text.", .hiMarkdownHighlight),
            ("Some `Marked` text.", .hiMarkdownInlineCode),
            ("Some <kbd>Marked</kbd> text.", .hiMarkdownKeyBadge),
            ("Some ==**Marked**== text.", .hiMarkdownHighlight),
        ] {
            // A line spacing of 2 leaves most of the line empty above the words.
            for lineHeight in [1.25, 2] {
                let view = try layOut(source, lineHeight: lineHeight)
                let fill = try XCTUnwrap(try fills(key, in: view).first, source)
                let letters = try capitals(of: "Marked", in: view)
                XCTAssertEqual(letters.top - fill.minY, fill.maxY - letters.baseline, accuracy: 1.5, source)
                XCTAssertGreaterThan(letters.top - fill.minY, 3, source)
                XCTAssertLessThan(fill.height, 26, source)
            }
        }
    }

    func testAFillAfterALineBreakEndsWithItsWords() throws {
        let view = try layOut("`First line\nand the second`\n")
        let fills = try fills(.hiMarkdownInlineCode, in: view)
        XCTAssertEqual(fills.count, 2)
        for fill in fills { XCTAssertLessThan(fill.width, 200) }
    }

    func testAWrappedFillDoesNotIncludeTheSpaceAtTheEndOfALine() throws {
        let words = Array(repeating: "words", count: 40).joined(separator: " ")
        let view = try layOut("`\(words)`\n")
        let fills = try fills(.hiMarkdownInlineCode, in: view)
        XCTAssertGreaterThan(fills.count, 1)
        let font = try XCTUnwrap(view.textStorage?.attribute(.font, at: 1, effectiveRange: nil) as? NSFont)
        let letter = ("m" as NSString).size(withAttributes: [.font: font]).width
        for fill in fills {
            // Five letters and a space for each word, without the last space.
            let count = (fill.width - 2) / letter
            XCTAssertEqual(count.truncatingRemainder(dividingBy: 6), 5, accuracy: 0.1)
        }
    }

    func testFillsOnLinesCloseToEachOtherDoNotOverlap() throws {
        let words = Array(repeating: "words", count: 60).joined(separator: " ")
        let view = try layOut("==\(words)==\n", lineHeight: 1)
        let fills = try fills(.hiMarkdownHighlight, in: view)
        XCTAssertGreaterThan(fills.count, 2)
        for (above, below) in zip(fills, fills.dropFirst()) {
            XCTAssertLessThanOrEqual(above.maxY, below.minY + 0.5)
        }
    }

    func testChineseAndEnglishHaveFillsOfOneHeight() throws {
        let view = try layOut("==Marked== and ==标记==\n")
        let fills = try fills(.hiMarkdownHighlight, in: view)
        XCTAssertEqual(fills.count, 2)
        XCTAssertEqual(fills[0].minY, fills[1].minY, accuracy: 0.5)
        XCTAssertEqual(fills[0].height, fills[1].height, accuracy: 0.5)
    }

    func testAHighlightReachesAroundAFormula() throws {
        let view = try layOut("The ==sum $\\frac{\\frac{a}{b}}{\\frac{c}{d}}$ grows==.\n")
        let fill = try XCTUnwrap(try fills(.hiMarkdownHighlight, in: view).first)
        var formula: MarkdownInlineImageGlyph?
        let storage = try XCTUnwrap(view.textStorage)
        storage.enumerateAttribute(
            .hiMarkdownInlineImageGlyph, in: NSRange(location: 0, length: storage.length)
        ) { value, _, _ in formula = formula ?? value as? MarkdownInlineImageGlyph }
        XCTAssertGreaterThanOrEqual(fill.height, try XCTUnwrap(formula).drawSize.height)
    }

    func testARowDrawnAsATableHasNoFillOfItsOwn() throws {
        let view = try layOut("| ==One== | `Two` |\n| --- | --- |\n| <kbd>Three</kbd> | ==Four== |\n")
        for key in NSAttributedString.Key.hiMarkdownTextFills { XCTAssertEqual(try fills(key, in: view), []) }
    }

    func testTheRestyledLineAlreadyRedrawsItsWrappedFills() throws {
        let words = Array(repeating: "一起看 tide pools", count: 9).joined(separator: " ")
        let source = "Notes\n\n==\(words)== `go()` <kbd>⇧</kbd>\n\nMore."
        let view = try layOut(source)
        let paragraph = (source as NSString).paragraphRange(for: (source as NSString).range(of: words))
        let dirty = try XCTUnwrap(view.partialRenderInvalidationRect(forCharacterRange: paragraph))
        for key in NSAttributedString.Key.hiMarkdownTextFills {
            let rectangles = try fills(key, in: view)
            XCTAssertFalse(rectangles.isEmpty)
            if key == .hiMarkdownHighlight { XCTAssertGreaterThan(rectangles.count, 1) }
            for rect in rectangles {
                let fill = rect.offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
                XCTAssertTrue(dirty.contains(fill), "\(dirty) misses \(key) at \(fill)")
            }
        }
    }

    func testTheColorIsDrawnBehindTheWords() throws {
        let view = try layOut("Plain and ==marked== text.\n")
        view.appearance = NSAppearance(named: .aqua)
        let fill = try XCTUnwrap(try fills(.hiMarkdownHighlight, in: view).first)
            .offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: fill))
        view.cacheDisplay(in: fill, to: bitmap)
        let color = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: 3)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(color.redComponent - color.blueComponent, 0.2, "\(color)")
    }
}
