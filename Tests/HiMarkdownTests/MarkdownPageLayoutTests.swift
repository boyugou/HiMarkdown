import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The rules that a page follows, measured on the page as it is laid out: one text column for all
/// lists, one edge for everything in an item, and one rhythm between the visible edges of blocks.
@MainActor
final class MarkdownPageLayoutTests: XCTestCase {
    private var container: MarkdownTextViewContainer!
    private var view: MarkdownTextView { container.textView }
    private var metrics: MarkdownPageMetrics { view.pageMetrics }

    private func layOut(_ source: String, size: Double = 17, caretAtEnd: Bool = true) throws {
        container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 820, height: 900))
        container.renderSettings = EditorRenderSettings.default.withBodyFontSize(size)
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        view.setSelectedRange(NSRange(location: caretAtEnd ? (source as NSString).length : 0, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))
    }

    /// Where `text` stands, without the space above and below its line.
    private func textRect(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws -> NSRect {
        let layout = try XCTUnwrap(view.layoutManager)
        let range = (view.string as NSString).range(of: text)
        XCTAssertNotEqual(range.location, NSNotFound, text, file: file, line: line)
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let row = layout.lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let ink = layout.boundingRect(forGlyphRange: glyphs, in: try XCTUnwrap(view.textContainer))
        return NSRect(x: ink.minX, y: row.minY, width: ink.width, height: row.height)
            .offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
    }

    private var column: (left: CGFloat, right: CGFloat) {
        let left = view.textContainerOrigin.x
        return (left, left + (view.textContainer?.size.width ?? 0))
    }

    private func style(at text: String) throws -> NSParagraphStyle {
        let range = (view.string as NSString).range(of: text)
        return try XCTUnwrap(
            view.textStorage?.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
        )
    }

    // MARK: - Lists

    func testEveryKindOfListHasTheSameTextColumn() throws {
        for size in [13.0, 17, 24] {
            try layOut("- Bullet\n\n1. One\n\n10. Ten\n\n100. Hundred\n\n- [ ] Task\n\n* Star\n\nEnd", size: size)
            let expected = try textRect("Bullet").minX
            for item in ["One", "Ten", "Hundred", "Task", "Star"] {
                XCTAssertEqual(try textRect(item).minX, expected, accuracy: 0.5, "\(item) at \(size)")
            }
            XCTAssertEqual(expected - column.left, metrics.listTextIndent, accuracy: 0.5)
            // The marker stays inside the page.
            XCTAssertGreaterThanOrEqual(try textRect("100.").minX, column.left)
        }
    }

    func testEveryLevelOfAListMovesByTheSameAmount() throws {
        try layOut("""
        1. First
           - Second
             - [ ] Third
               1. Fourth
        - Outer
          1. Inner

        End
        """)
        let columns = try ["First", "Second", "Third", "Fourth"].map { try textRect($0).minX }
        for (outer, inner) in zip(columns, columns.dropFirst()) {
            XCTAssertEqual(inner - outer, metrics.listLevelIndent, accuracy: 0.5)
        }
        XCTAssertEqual(try textRect("Inner").minX, columns[1], accuracy: 0.5)
    }

    func testTabsInFrontOfALinePlaceItLikeSpaces() throws {
        try layOut("- item\n\n\tmore text\n\t- inner\n\t\t- deep\n\n1. one\n\t1. two\n\t\t- [ ] task\n\nEnd")
        let outer = try textRect("item").minX
        for (text, level) in [("more text", 0), ("inner", 1), ("deep", 2), ("one", 0), ("two", 1), ("task", 2)] {
            let expected = outer + CGFloat(level) * metrics.listLevelIndent
            XCTAssertEqual(try textRect(text).minX, expected, accuracy: 0.5, text)
        }
    }

    func testDeepLevelsKeepRoomForTheirTextOnAPhone() {
        for size in stride(from: CGFloat(13), through: 53, by: 4) {
            let metrics = MarkdownPageMetrics(bodySize: size)
            // A quarter of the column is left on the sixth level.
            XCTAssertLessThan(metrics.listTextIndent(depth: 5), 351 * 0.75, "at \(size)")
            XCTAssertGreaterThan(metrics.listLevelIndent, 16, "at \(size)")
        }
    }

    func testAWrappedItemContinuesUnderItsText() throws {
        let words = String(repeating: "word ", count: 60)
        try layOut("10. \(words)\n\n    \(words)\n\nEnd")
        for text in ["10. word", "    word"] {
            XCTAssertEqual(try style(at: text).headIndent, metrics.listTextIndent, accuracy: 0.5)
        }
    }

    func testEverythingInAnItemStandsAtItsText() throws {
        try layOut("""
        1. Item

           Paragraph

           ```swift
           let code = 1
           ```

           > Quote

           > [!NOTE]
           > Callout

           | A | B |
           | - | - |
           | 1 | 2 |

        End
        """)
        let text = try textRect("Item").minX
        XCTAssertEqual(try textRect("Paragraph").minX, text, accuracy: 0.5)
        let code = try XCTUnwrap(view.codeBlockPanels().first).rect
        let quotes = view.quoteDecorations(in: view.bounds)
        let callout = try XCTUnwrap(quotes.callouts.first).panel
        let table = try XCTUnwrap(view.blockImageGlyphDrawRects().first).rect
        XCTAssertEqual(try XCTUnwrap(quotes.bars.first).rect.minX, text, accuracy: 0.5)
        for (name, block) in [("code", code), ("callout", callout), ("table", table)] {
            XCTAssertEqual(block.minX, text, accuracy: 1, name)
            XCTAssertEqual(block.maxX, column.right, accuracy: 1, name)
        }
    }

    func testTheSecondParagraphOfADefinitionStandsUnderTheFirst() throws {
        try layOut("Term\n: The first paragraph\n\n  The second paragraph\n\nEnd")
        XCTAssertEqual(try textRect("The second").minX, try textRect("The first").minX, accuracy: 0.5)
    }

    // MARK: - Rhythm

    /// From the edge of what is above to the edge of what is below. A line of text has its edge
    /// `textRise` closer to its letters, because it has more empty space above them than below.
    private func gaps(around block: NSRect) throws -> (above: CGFloat, below: CGFloat) {
        (
            block.minY - (try textRect("Before").maxY + metrics.textRise),
            try textRect("After").minY + metrics.textRise - block.maxY
        )
    }

    func testEveryPanelHasTheSameDistanceToTheText() throws {
        for size in [13.0, 17, 24] {
            let blocks: [(String, String, () -> NSRect?)] = [
                ("quote", "> Words\n> more", { self.view.quoteDecorations(in: self.view.bounds).bars.first?.rect }),
                (
                    "callout",
                    "> [!TIP]\n> Words",
                    { self.view.quoteDecorations(in: self.view.bounds).callouts.first?.panel }
                ),
                ("code", "```\ncode\n```", { self.view.codeBlockPanels().first?.rect }),
                ("indented code", "    code\n    more", { self.view.codeBlockPanels().first?.rect }),
                ("table", "| A |\n| - |\n| 1 |", { self.view.blockImageGlyphDrawRects().first?.rect }),
                ("formula", "$$\nx^2\n$$", { self.view.blockImageGlyphDrawRects().first?.rect }),
                ("formula on one line", "$$x^2$$", { self.view.blockImageGlyphDrawRects().first?.rect }),
                ("long formula", "$$\nx^2\n+ y^2\n+ z^2\n$$", { self.view.blockImageGlyphDrawRects().first?.rect })
            ]
            for (name, source, rect) in blocks {
                try layOut("Before\n\n\(source)\n\nAfter", size: size)
                let gaps = try gaps(around: try XCTUnwrap(rect(), name))
                XCTAssertEqual(gaps.above, metrics.panelGap, accuracy: 1, "above \(name) at \(size)")
                XCTAssertEqual(gaps.below, metrics.panelGap, accuracy: 1, "below \(name) at \(size)")
            }
        }
    }

    func testPanelsNextToEachOtherKeepTheDistanceOfPanels() throws {
        try layOut("```\none\n```\n\n```\ntwo\n```\n\n    three\n\n> [!NOTE]\n> four\n\n> [!TIP]\n> five\n\nEnd")
        let quotes = view.quoteDecorations(in: view.bounds)
        let panels = view.codeBlockPanels().map(\.rect) + quotes.callouts.map(\.panel)
        XCTAssertEqual(panels.count, 5)
        for (above, below) in zip(panels, panels.dropFirst()) {
            XCTAssertEqual(below.minY - above.maxY, metrics.panelGap, accuracy: 1)
        }
    }

    func testAPanelNeedsNoEmptyLineForItsDistance() throws {
        try layOut("Before\n```\ncode\n```\nAfter")
        let gaps = try gaps(around: try XCTUnwrap(view.codeBlockPanels().first).rect)
        XCTAssertEqual(gaps.above, metrics.panelGap, accuracy: 1)
        XCTAssertEqual(gaps.below, metrics.panelGap, accuracy: 1)
    }

    func testParagraphsAndItemsKeepTheirDistances() throws {
        try layOut("First\n\nSecond\n\n- Tight\n- List\n\nThird\n\n- Loose\n\n- Other\n\nEnd")
        func gap(_ above: String, _ below: String) throws -> CGFloat { try textRect(below).minY - textRect(above).maxY }
        XCTAssertEqual(try gap("First", "Second"), metrics.paragraphGap, accuracy: 0.5)
        XCTAssertEqual(try gap("Second", "Tight"), metrics.paragraphGap, accuracy: 0.5)
        XCTAssertEqual(try gap("Tight", "List"), metrics.tightGap, accuracy: 0.5)
        XCTAssertEqual(try gap("Loose", "Other"), metrics.paragraphGap, accuracy: 0.5)
    }

    func testAHeadingBelongsToTheTextBelowIt() throws {
        for level in 1...6 {
            let heading = String(repeating: "#", count: level)
            try layOut("Before\n\n\(heading) Title\n\nAfter\n\nEnd")
            let title = try textRect("Title")
            let above = title.minY - (try textRect("Before").maxY)
            let below = try textRect("After").minY - title.maxY
            XCTAssertGreaterThan(above, 2 * below, "level \(level)")
            XCTAssertLessThan(below, metrics.paragraphGap, "level \(level)")
            if level <= 3 { XCTAssertGreaterThanOrEqual(above, 1.6 * metrics.bodySize - 0.5) }
            // The same without empty lines.
            try layOut("Before\n\(heading) Title\nAfter\n\nEnd")
            XCTAssertEqual(try textRect("Title").minY - textRect("Before").maxY, above, accuracy: 0.5)
            XCTAssertEqual(try textRect("After").minY - textRect("Title").maxY, below, accuracy: 0.5)
        }
    }

    func testAPageStartsWithoutExtraSpace() throws {
        for source in ["Title", "# Title", "### Title"] {
            try layOut("\(source)\n\nEnd")
            XCTAssertEqual(try textRect("Title").minY, view.textContainerOrigin.y, accuracy: 0.5, source)
        }
    }

    func testARuleStandsInTheMiddleOfItsSpace() throws {
        try layOut("Before\n\n---\n\nAfter\n\nEnd")
        let rule = try XCTUnwrap(view.thematicBreakRules(in: view.bounds).first).rect
        XCTAssertEqual(rule.height, metrics.ruleWidth)
        let gaps = try gaps(around: rule)
        XCTAssertEqual(gaps.above, metrics.ruleGap, accuracy: 1)
        XCTAssertEqual(gaps.below, metrics.ruleGap, accuracy: 1)
    }

    // MARK: - Quotes, callouts and code

    func testQuotedTextLooksLikeTheTextAroundIt() throws {
        try layOut("Plain\nplain two\n\n> Quoted\n> quoted two\n\n> [!NOTE]\n> Called\n> called two\n\nEnd")
        func pitch(
            _ first: String,
            _ second: String
        ) throws -> CGFloat { try textRect(second).minY - textRect(first).minY }
        let storage = try XCTUnwrap(view.textStorage)
        func color(_ text: String) -> NSColor? {
            storage.attribute(
                .foregroundColor, at: (view.string as NSString).range(of: text).location, effectiveRange: nil
            ) as? NSColor
        }
        let expected = try pitch("Plain", "plain two")
        XCTAssertEqual(try pitch("Quoted", "quoted two"), expected, accuracy: 0.5)
        XCTAssertEqual(try pitch("Called", "called two"), expected, accuracy: 0.5)
        XCTAssertEqual(color("Quoted"), color("Plain"))
        XCTAssertEqual(color("Called"), color("Plain"))
    }

    func testACalloutHasTheSamePaddingAboveAndBelow() throws {
        for size in [13.0, 17, 24] {
            try layOut("> [!WARNING]\n> Words\n\nEnd", size: size)
            let panel = try XCTUnwrap(view.quoteDecorations(in: view.bounds).callouts.first).panel
            XCTAssertEqual(
                try textRect("WARNING").minY + metrics.textRise - panel.minY, metrics.calloutPadding, accuracy: 1
            )
            XCTAssertEqual(
                panel.maxY - (try textRect("Words").maxY + metrics.textRise), metrics.calloutPadding, accuracy: 1
            )
        }
    }

    func testALongCodeLineContinuesTwoCharactersFurtherInAndKeepsNamesWhole() throws {
        let call = "    someFunction(" + (0..<8).map { "argumentNumber\($0): valueNumber\($0)" }
            .joined(separator: ", ") + ")"
        try layOut("```swift\nstart()\n\(call)\n```\n\nEnd")
        let layout = try XCTUnwrap(view.layoutManager)
        let line = (view.string as NSString).range(of: call)
        let character = try textRect("tart()").minX - textRect("start()").minX
        let indent = try textRect("someFunction").minX
        var rows: [String] = []
        layout.enumerateLineFragments(
            forGlyphRange: layout.glyphRange(forCharacterRange: line, actualCharacterRange: nil)
        ) { _, used, _, glyphs, _ in
            let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            if !rows.isEmpty {
                XCTAssertEqual(used.minX + self.view.textContainerOrigin.x, indent + 2 * character, accuracy: 0.5)
            }
            rows.append((self.view.string as NSString).substring(with: characters))
        }
        XCTAssertGreaterThan(rows.count, 1)
        for row in rows.dropLast() { XCTAssertEqual(row.last, " ", row) }
    }

    func testCodeInAQuoteAndInACalloutKeepsItsColors() throws {
        for container in ["", "> ", "> [!NOTE]\n> "] {
            try layOut(
                container +
                    "```swift\n\(container.isEmpty ? "" : "> ")let value = 1\n\(container.isEmpty ? "" : "> ")```\n\nEnd"
            )
            let settings = self.container.renderSettings
            let theme = SyntaxTheme(codeBlockTheme: settings.codeBlockTheme, palette: settings.palette)
            let storage = try XCTUnwrap(view.textStorage)
            let keyword = (view.string as NSString).range(of: "let").location
            let color = storage.attribute(.foregroundColor, at: keyword, effectiveRange: nil) as? NSColor
            XCTAssertEqual(try components(of: color), try components(of: theme.color(for: .keyword)), container)
        }
    }

    private func components(of color: NSColor?) throws -> [CGFloat] {
        var result: NSColor?
        try XCTUnwrap(NSAppearance(named: .aqua)).performAsCurrentDrawingAppearance {
            result = color?.usingColorSpace(.sRGB)
        }
        let color = try XCTUnwrap(result)
        return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
    }

    func testCodeBehindAListMarkerStandsBelowTheMarkerAtTheTextOfTheItem() throws {
        try layOut("- ```swift\n  let code = 1\n  ```\n- Next\n\nEnd")
        let panel = try XCTUnwrap(view.codeBlockPanels().first).rect
        let next = try textRect("Next")
        XCTAssertEqual(view.codeBlockPanels().count, 1)
        XCTAssertEqual(panel.minX, next.minX, accuracy: 1)
        XCTAssertEqual(try textRect("let code").minX, next.minX + metrics.codeInset, accuracy: 1)
        XCTAssertEqual(panel.minY - (try textRect("- ").maxY), metrics.tightGap, accuracy: 1)
        XCTAssertEqual(next.minY + metrics.textRise - panel.maxY, metrics.panelGap, accuracy: 1)
    }

    func testIndentedCodeInAQuoteAndInACalloutHasAPanel() throws {
        for (source, inset) in [
            ("> Words\n>\n>     code\n>       more", 0),
            ("> [!NOTE]\n>\n>     code\n>       more", 1.0)
        ] {
            try layOut(source + "\n\nEnd")
            let panel = try XCTUnwrap(view.codeBlockPanels().first, source).rect
            XCTAssertEqual(panel.minX - column.left, metrics.quoteIndent, accuracy: 1, source)
            XCTAssertEqual(column.right - panel.maxX, inset * metrics.calloutTrailingPadding, accuracy: 1, source)
            let code = try textRect("code")
            XCTAssertEqual(code.minX, panel.minX + metrics.codeInset, accuracy: 1, source)
            XCTAssertGreaterThan(try textRect("more").minX, code.minX + 10, source)
            XCTAssertEqual(
                panel.maxY - (try textRect("more").maxY + metrics.textRise), metrics.codePadding, accuracy: 1, source
            )
        }
    }

    func testCodeStartsAtTheSamePlaceHoweverFarItsFenceIsIndented() throws {
        let fences = ["```\ncode\n```", "   ```\n   code\n   ```", "    code"]
        let starts = try fences.map { source in
            try layOut(source + "\n\nEnd")
            return try textRect("code").minX - column.left
        }
        for start in starts { XCTAssertEqual(start, metrics.codeInset, accuracy: 0.5) }
    }

    func testAHeadingInAnItemOrAQuoteHasRoomForItsLetters() throws {
        try layOut("# Heading\n\nEnd")
        let height = try textRect("Heading").height
        for source in ["- # Heading", "1. # Heading", "> # Heading", "> - # Heading"] {
            try layOut(source + "\n\nEnd")
            XCTAssertEqual(try textRect("Heading").height, height, accuracy: 1, source)
        }
    }

    func testTheFirstLetterOfAHeadingMovesNothing() throws {
        try layOut("Before\n\n## \n\nAfter\n\nEnd")
        let unfinished = try textRect("After").minY
        try layOut("Before\n\n## T\n\nAfter\n\nEnd")
        XCTAssertEqual(try textRect("After").minY, unfinished, accuracy: 0.5)
    }

    func testTextBehindACommentStaysInItsLine() throws {
        try layOut("Before\n\n<!-- note -->\n\nEnd")
        let alone = try textRect("<!--").minY
        try layOut("Before\n\n<!-- note --> text\n\nEnd")
        XCTAssertEqual(try textRect("text").minY, alone, accuracy: 3)
    }

    func testDrawingTheTopOfALongPageLaysOutNothingFarBelow() throws {
        let sources = [
            "```\n" + String(repeating: "let value = 1\n", count: 4_000) + "```",
            String(repeating: "> Quoted text\n", count: 4_000),
            String(repeating: "> [!NOTE]\n> Text\n\n", count: 2_000)
        ]
        for source in sources {
            container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 820, height: 900))
            container.updateText(source)
            container.applyMarkdownRendering(preservingSelection: true)
            let manager = try XCTUnwrap(view.layoutManager)
            let top = NSRect(x: 0, y: 0, width: 700, height: 400)
            _ = view.codeBlockPanels(in: top)
            _ = view.quoteDecorations(in: top)
            _ = view.thematicBreakRules(in: top)
            XCTAssertLessThan(
                manager.firstUnlaidCharacterIndex(), (source as NSString).length / 2, String(source.prefix(20))
            )
        }
    }

    // MARK: - Clicks between blocks

    func testAClickBetweenBlocksMeansTheNearerLine() throws {
        try layOut("Before\n\n## Title\n\nAfter\n\n```\ncode\n```\n\nEnd")
        let above = try textRect("Before")
        let title = try textRect("Title")
        let upper = try XCTUnwrap(view.pointOnText(besideGapAt: NSPoint(x: above.maxX, y: above.maxY + 3)))
        XCTAssertEqual(view.characterIndexForInsertion(at: upper), 6)
        let lower = try XCTUnwrap(view.pointOnText(besideGapAt: NSPoint(x: title.minX, y: title.minY - 3)))
        XCTAssertEqual(
            (view.string as NSString).lineRange(for: NSRange(
                location: view.characterIndexForInsertion(at: lower), length: 0
            )),
            (view.string as NSString).range(of: "## Title\n")
        )
        XCTAssertNil(view.pointOnText(besideGapAt: NSPoint(x: above.midX, y: above.midY)))
        let panel = try XCTUnwrap(view.codeBlockPanels().first).rect
        XCTAssertNil(view.pointOnText(besideGapAt: NSPoint(x: panel.midX, y: panel.minY - 2)))
    }

    func testIndentedCodeInAnItemStandsAtItsText() throws {
        // Below a line of code a dash is code too. The code stands where its first line says.
        try layOut("1. Item\n\n       code\n\n       - more\n\nEnd")
        let item = try textRect("Item").minX
        XCTAssertEqual(view.codeBlockPanels().count, 1)
        XCTAssertEqual(try XCTUnwrap(view.codeBlockPanels().first).rect.minX, item, accuracy: 1)
        XCTAssertEqual(try textRect("code").minX, item + metrics.codeInset, accuracy: 1)
        XCTAssertEqual(try textRect("- more").minX, item + metrics.codeInset, accuracy: 1)
        try layOut("> 1. Item\n>\n>        code\n\nEnd")
        XCTAssertEqual(try textRect("code").minX, try textRect("Item").minX + metrics.codeInset, accuracy: 1)
    }

    func testAPipeInAQuoteMakesNoTable() throws {
        for marker in ["", "[!NOTE]\n> "] {
            try layOut("> \(marker)use a | b here\n> second line\n\nEnd")
            XCTAssertEqual(try textRect("second").minY, try textRect("use a").maxY, accuracy: 0.5)
        }
    }

    func testTextBelowAnInnerCalloutThatEndsInAnEmptyLineKeepsItsDistance() throws {
        try layOut("> > [!NOTE]\n> > text\n> >\n> after\n\nEnd")
        let panel = try XCTUnwrap(view.quoteDecorations(in: view.bounds).callouts.first).panel
        XCTAssertGreaterThanOrEqual(try textRect("after").minY - panel.maxY, metrics.paragraphGap - 1)
        let padding = panel.maxY - (try textRect("text").maxY)
        try layOut("> > [!NOTE]\n> > text\n>\n> after\n\nEnd")
        let other = try XCTUnwrap(view.quoteDecorations(in: view.bounds).callouts.first).panel
        XCTAssertEqual(padding, other.maxY - (try textRect("text").maxY), accuracy: 1, "the empty line takes no room")
    }

    func testTextBehindAClosingTagStartsAtTheColumn() throws {
        try layOut("<details>\n<summary>Title</summary>\n\nInside\n\n</details> More text\n\nEnd")
        XCTAssertEqual(try textRect("More").minX, column.left, accuracy: 0.5)
    }

    func testTextBehindAClosingTagKeepsItsDistance() throws {
        try layOut("Before\n\n</details>\nMore text\n\nEnd")
        XCTAssertGreaterThanOrEqual(try textRect("More").minY - (try textRect("Before").maxY), metrics.paragraphGap - 1)
    }

    func testTextBehindACommentIsNotPartOfTheItemAbove() throws {
        try layOut("- item\n<!-- note --> text\n\nEnd")
        XCTAssertEqual(try textRect("<!--").minX, column.left, accuracy: 0.5)
    }

    func testAWidePictureFillsTheColumnItStandsIn() throws {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2000, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).base64EncodedString()
        for (prefix, leading, trailing) in [
            ("", 0, 0), ("- Item\n\n  ", metrics(at: 17).listTextIndent, 0), ("> ", metrics(at: 17).quoteIndent, 0),
            ("> [!NOTE]\n> ", metrics(at: 17).quoteIndent, metrics(at: 17).calloutTrailingPadding)
        ] {
            try layOut("\(prefix)![picture](data:image/png;base64,\(data))\n\nEnd")
            let carrier = (view.string as NSString).range(of: "picture").location
            var range = NSRange()
            let preview = try XCTUnwrap(view.textStorage?.attribute(
                .hiMarkdownImagePreview, at: carrier, effectiveRange: &range
            ) as? MarkdownImagePreview, prefix)
            let rect = try XCTUnwrap(view.imagePreviewDrawRect(preview, carrierRange: range))
            XCTAssertEqual(rect.minX, column.left + leading, accuracy: 1, prefix)
            XCTAssertEqual(rect.maxX, column.right - trailing, accuracy: 1, prefix)
            // Its hidden address takes no line of its own.
            XCTAssertLessThan(try textRect("End").minY - rect.maxY, 40, prefix)
        }
    }

    private func metrics(at size: CGFloat) -> MarkdownPageMetrics { MarkdownPageMetrics(bodySize: size) }

    /// Text without a fence around it, such as pasted JSON. Finding the list items around its lines
    /// once took time that grew with the square of their number.
    func testALongStretchOfIndentedTextIsReadOnce() {
        let entry = "  \"entry\": {\n    \"name\": \"value\",\n      \"list\": [\n        1\n      ]\n  },\n"
        func seconds(_ count: Int) -> TimeInterval {
            let source = "{\n" + String(repeating: entry, count: count) + "}" as NSString
            var lines: [Int] = []
            var start = 0
            while start < source.length {
                lines.append(start)
                start = NSMaxRange(source.lineRange(for: NSRange(location: start, length: 0)))
            }
            let begin = Date()
            var lists = MarkdownListIndent.DepthResolver(source: source)
            for line in lines { XCTAssertNil(lists.enclosure(ofLineAt: line, continuesText: true)) }
            return Date().timeIntervalSince(begin)
        }
        _ = seconds(100)
        let short = (0..<3).map { _ in seconds(300) }.min() ?? 0
        XCTAssertLessThan(seconds(3000), max(short, 0.001) * 40)
    }
}
