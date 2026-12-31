import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownListRenderingTests: XCTestCase {
    private let systemSubtleMarkupColor = ThemePalette(theme: .system).color(.secondaryText)

    func testNestedListInsideCalloutStepsIndentPerLevel() {
        // A nested list item inside an alert callout must sit visually deeper
        // than its parent, matching a plain (non-quoted) nested list — see
        // MarkdownNestedListRenderingTests.testUnorderedNestingIncreasesHeadIndent
        // for that already-correct baseline. Depth resets correctly for a
        // sibling after a deeper child (not a running/accumulating offset).
        let source = """
        > [!TIP]
        > - top item
        >   - nested item
        > - second top item

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        func headIndent(of text: String) -> CGFloat? {
            let loc = (source as NSString).range(of: text).location
            return (rendered.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle)?.headIndent
        }
        let topIndent = try? XCTUnwrap(headIndent(of: "top item"))
        let nestedIndent = try? XCTUnwrap(headIndent(of: "nested item"))
        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!, "a nested item must sit deeper than its parent")
        XCTAssertEqual(
            headIndent(of: "second top item"),
            topIndent,
            "a sibling after a nested child resets to the top-level indent"
        )
    }

    func testNestedTaskListInsideCalloutStepsIndentPerLevel() {
        let source = """
        > [!TIP]
        > - [ ] top task
        >   - [x] nested task

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        func headIndent(of text: String) -> CGFloat? {
            let loc = (source as NSString).range(of: text).location
            return (rendered.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle)?.headIndent
        }
        let topIndent = try? XCTUnwrap(headIndent(of: "top task"))
        let nestedIndent = try? XCTUnwrap(headIndent(of: "nested task"))
        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!, "a nested task must sit deeper than its parent")
    }

    func testNestedListBulletGlyphShapeVariesByDepthInsideACallout() {
        // The bullet glyph's SHAPE (disc/ring/square) also cycles by nesting
        // depth at the top level; inside a callout it was previously always
        // depth 0 regardless of actual nesting, because the synthetic quoted
        // list block's markupRange started at the marker itself rather than
        // at the item's own leading whitespace.
        let source = """
        > [!TIP]
        > - top item
        >   - nested item

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        var depthsByLocation: [Int: Int] = [:]
        rendered.enumerateAttribute(.hiMarkdownBulletGlyph, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, range, _ in
            if let glyph = value as? MarkdownBulletGlyph { depthsByLocation[range.location] = glyph.depth }
        }
        let topBulletLocation = (source as NSString).range(of: "- top item").location
        let nestedBulletLocation = (source as NSString).range(of: "- nested item").location
        XCTAssertEqual(depthsByLocation[topBulletLocation], 0)
        XCTAssertEqual(depthsByLocation[nestedBulletLocation], 1)
    }

    func testQuotedOrderedListItemRendersTabularMarkerAndStepsIndentIn() {
        // Ordered lists inside a quote/callout previously had no styling
        // support at all (unlike heading/task/unordered/fenced-code/table),
        // so the marker showed as unstyled plain text. Mirrors the
        // unordered/task quoted-list tests: right-aligned tabular marker,
        // kerned trailing space, and depth-aware indent that resets for a
        // sibling after a nested child.
        let source = """
        > 1. top item
        >    1. nested item
        > 2. second top item

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        func headIndent(of text: String) -> CGFloat? {
            let loc = (source as NSString).range(of: text).location
            return (rendered.attribute(.paragraphStyle, at: loc, effectiveRange: nil) as? NSParagraphStyle)?.headIndent
        }
        let topIndent = try? XCTUnwrap(headIndent(of: "top item"))
        let nestedIndent = try? XCTUnwrap(headIndent(of: "nested item"))
        XCTAssertNotNil(topIndent)
        XCTAssertNotNil(nestedIndent)
        XCTAssertGreaterThan(nestedIndent!, topIndent!, "a nested ordered item must sit deeper than its parent")
        XCTAssertEqual(
            headIndent(of: "second top item"),
            topIndent,
            "a sibling after a nested child resets to the top-level indent"
        )

        let markerLoc = (source as NSString).range(of: "1.").location
        let markerFont = rendered.attribute(.font, at: markerLoc, effectiveRange: nil) as? NSFont
        let expectedFont = MarkdownAttributeRenderer().orderedMarkerFont()
        XCTAssertEqual(
            markerFont,
            expectedFont,
            "the marker uses the tabular-figure ordered-marker font, matching a top-level ordered item"
        )
        let trailingSpaceLoc = markerLoc + 2
        XCTAssertNotNil(
            rendered.attribute(.kern, at: trailingSpaceLoc, effectiveRange: nil),
            "the marker's trailing space is kerned, matching the top-level ordered marker"
        )
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testTaskListInsideCalloutRendersCheckboxGlyphsAndStrikethrough() {
        // A task list nested in an alert callout (not just a plain
        // blockquote) must still get the checkbox glyph and completed-task
        // strikethrough — the callout's own body styling must not suppress
        // the task-list overlay pass.
        let source = """
        > [!NOTE]
        > - [ ] first task
        > - [x] second task

        After.
        """
        let caret = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: caret, length: 0)]
        )
        var checkboxGlyphCount = 0
        rendered.enumerateAttribute(.hiMarkdownCheckboxGlyph, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value != nil { checkboxGlyphCount += 1 }
        }
        XCTAssertEqual(checkboxGlyphCount, 2, "both tasks in the callout get a checkbox glyph")
        let secondTaskRange = (source as NSString).range(of: "second task")
        var sawStrikethrough = false
        rendered.enumerateAttribute(.strikethroughStyle, in: secondTaskRange) { value, _, _ in
            if value != nil { sawStrikethrough = true }
        }
        XCTAssertTrue(sawStrikethrough, "the completed task's text is struck through")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testRendererKeepsInactiveOrderedListMarkerSubtlyVisible() {
        let source = "12. Ordered item\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, systemSubtleMarkupColor)
    }

    func testRendererThemesInactiveOrderedListMarkerAsSubtleSourceMarkup() {
        let source = "12. Ordered item\nPlain paragraph"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, palette.color(.secondaryText))
    }

    func testRendererReplacesInactiveUnorderedListMarkerWithBullet() {
        // Inactive `-` markers carry a .hiMarkdownBulletGlyph overlay that the
        // text view draws as a depth-styled bullet, so the marker's own
        // foreground color goes clear.
        let source = "- List item\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let attachment = rendered.attribute(.hiMarkdownBulletGlyph, at: 0, effectiveRange: nil) as? MarkdownBulletGlyph

        XCTAssertEqual(markerColor, .clear)
        XCTAssertNotNil(attachment)
    }

    func testRendererLeavesBareUnorderedMarkerLiteralUntilSpaceCommits() {
        // A bare `-` (no following space) is not yet a committed list item, so it
        // renders as plain literal text — no bullet glyph, marker visible — until
        // the committing space is typed. The ordered `1.` marker stays subtly
        // visible (caret-scoped) when inactive.
        let source = "-\n1.\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let bulletColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let bulletAttachment = rendered.attribute(
            .hiMarkdownBulletGlyph,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownBulletGlyph
        let orderedMarkerColor = rendered.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor

        XCTAssertNotEqual(bulletColor, .clear, "A bare `-` should stay visible literal text, not be concealed")
        XCTAssertNil(bulletAttachment, "A bare `-` should not draw a bullet until the committing space is typed")
        XCTAssertEqual(orderedMarkerColor, systemSubtleMarkupColor)
    }

    func testRendererCommitsBulletWhenEmptyMarkerHasTrailingSpace() {
        // `- ` (marker + space, empty content) is committed by the space, so the
        // bullet renders and the marker is concealed even on an inactive line.
        let source = "- \nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let bulletAttachment = rendered.attribute(
            .hiMarkdownBulletGlyph,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownBulletGlyph

        XCTAssertEqual(markerColor, .clear, "A committed `- ` marker is concealed under the bullet")
        XCTAssertNotNil(bulletAttachment, "A `- ` with a trailing space commits the bullet")
    }

    func testRendererShowsCheckboxGlyphForInactiveTask() {
        // An inactive (caret elsewhere) task draws the bullet and a real checkbox
        // as attachment glyphs, concealing the literal source.
        let source = "- [ ] Task item\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )

        XCTAssertEqual(rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, .clear)
        XCTAssertTrue(rendered.attribute(.hiMarkdownCheckboxGlyph, at: 2, effectiveRange: nil) is MarkdownCheckboxGlyph)
    }

    func testUnorderedListMarkerFrozenAndIndentStableWhenActive() {
        // Frozen render: focusing a bullet item must not reveal the raw `-` or
        // shift the text. The marker stays concealed and the paragraph indent is
        // identical whether or not the caret is on the line.
        let source = "- Item one\n- Item two"
        let renderer = MarkdownAttributeRenderer()
        let activeLocation = (source as NSString).range(of: "Item one").location
        let inactive = renderer.render(source, width: 800)
        let active = renderer.render(source, width: 800, activeRanges: [NSRange(location: activeLocation, length: 0)])

        XCTAssertEqual(active.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, .clear)
        let inactiveIndent = (inactive.attribute(
            .paragraphStyle,
            at: activeLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.firstLineHeadIndent
        let activeIndent = (active.attribute(
            .paragraphStyle,
            at: activeLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle)?.firstLineHeadIndent
        XCTAssertEqual(inactiveIndent, activeIndent)
    }

    func testRendererIndentsUnorderedListContentLikeNativeListText() {
        let source = "- List item"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "List").location
        let paragraph = try! XCTUnwrap(rendered.attribute(
            .paragraphStyle,
            at: contentLocation,
            effectiveRange: nil
        ) as? NSParagraphStyle)

        let metrics = MarkdownPageMetrics(bodySize: 17)
        XCTAssertEqual(paragraph.headIndent, metrics.listTextIndent, accuracy: 0.01)
        XCTAssertEqual(paragraph.firstLineHeadIndent, metrics.listTextIndent - metrics.bulletWidth, accuracy: 0.01)
    }

    func testRendererRightAlignsOrderedListNumbersSoContentLeftAligns() {
        let source = "1. one\n2. two\n10. ten\n11. eleven"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        func paragraph(atWord word: String) -> NSParagraphStyle {
            let location = (source as NSString).range(of: word).location
            return try! XCTUnwrap(rendered.attribute(
                .paragraphStyle,
                at: location,
                effectiveRange: nil
            ) as? NSParagraphStyle)
        }
        let oneDigit = paragraph(atWord: "one")
        let twoDigit = paragraph(atWord: "ten")

        // Every item's content (and wrapped lines) share one left edge,
        // regardless of how many digits the number has.
        XCTAssertEqual(oneDigit.headIndent, twoDigit.headIndent, accuracy: 0.01)
        // The number is right-aligned within the marker column: a narrower
        // 1-digit number is pushed further right than a wider 2-digit number, so
        // both numbers' right edges meet the shared content edge.
        XCTAssertGreaterThan(oneDigit.firstLineHeadIndent, twoDigit.firstLineHeadIndent)
        // The marker occupies a real reserved column ahead of the content.
        XCTAssertGreaterThan(oneDigit.headIndent, oneDigit.firstLineHeadIndent)
    }

    func testOrderedAndUnorderedItemsShareOneTextColumn() {
        let ordered = MarkdownAttributeRenderer().render("10. One", width: 800)
        let unordered = MarkdownAttributeRenderer().render("- One", width: 800)
        let orderedParagraph = try! XCTUnwrap(ordered.attribute(
            .paragraphStyle,
            at: 0,
            effectiveRange: nil
        ) as? NSParagraphStyle)
        let unorderedParagraph = try! XCTUnwrap(unordered.attribute(
            .paragraphStyle,
            at: 0,
            effectiveRange: nil
        ) as? NSParagraphStyle)

        // Both markers end next to the same text column.
        XCTAssertEqual(orderedParagraph.headIndent, unorderedParagraph.headIndent, accuracy: 0.01)
        XCTAssertGreaterThan(orderedParagraph.firstLineHeadIndent, 0)
        XCTAssertLessThan(orderedParagraph.firstLineHeadIndent, orderedParagraph.headIndent)
    }

    func testRendererKeepsParenOrderedListMarkerSubtlyVisible() {
        let source = "7) Ordered item\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, systemSubtleMarkupColor)
    }

    func testRendererConcealsInactiveTaskListMarkup() {
        let source = "- [ ] Todo\nPlain paragraph"
        let paragraphLocation = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: paragraphLocation, length: 0)]
        )
        let markerColor = rendered.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor

        XCTAssertEqual(markerColor, .clear)
    }

    func testActiveTaskKeepsCheckboxGlyphFrozen() {
        // Frozen-render: the checkbox glyph stays visible even when the caret
        // is on the task line. The `[ ]` source remains in storage (source
        // fidelity) but is concealed and replaced by the attachment glyph;
        // toggling between checked / unchecked still works because the
        // attachment is rebuilt every render from `isCompleted`.
        let source = "- [ ]"
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 2, length: 0)]
        )

        XCTAssertTrue(rendered.attribute(.hiMarkdownCheckboxGlyph, at: 2, effectiveRange: nil) is MarkdownCheckboxGlyph)
    }

    func testUnfinishedCheckboxKeepsTheBracketsAndTheSurroundingListVisible() throws {
        let renderer = MarkdownAttributeRenderer()
        for prefix in ["- ", "1. ", "  - ", "> - ", "> 2. "] {
            for state in [" ", "x", "X"] {
                let source = prefix + "[" + state + "]"
                let bracket = prefix.utf16.count
                let end = source.utf16.count
                for selection in [
                    NSRange(location: end - 1, length: 0), NSRange(location: end, length: 0),
                    NSRange(location: bracket + 1, length: 1)
                ] {
                    let rendered = renderer.render(source, width: 600, activeRanges: [selection])
                    XCTAssertNil(rendered.attribute(.hiMarkdownCheckboxGlyph, at: bracket, effectiveRange: nil), source)
                    for i in bracket..<end {
                        let font = try XCTUnwrap(rendered.attribute(.font, at: i, effectiveRange: nil) as? NSFont)
                        XCTAssertGreaterThan(font.pointSize, 1, source)
                        XCTAssertNil(
                            rendered.attribute(.hiMarkdownFrozenBlockMarkup, at: i, effectiveRange: nil),
                            source
                        )
                    }
                }
                let committed = renderer.render(
                    source + " ", width: 600, activeRanges: [NSRange(location: end + 1, length: 0)]
                )
                XCTAssertNotNil(committed.attribute(.hiMarkdownCheckboxGlyph, at: bracket, effectiveRange: nil), source)
            }
        }
    }

    func testInactiveEmptyTaskShowsUncheckedGlyph() {
        let source = "- [ ]\nPlain"
        let plain = (source as NSString).range(of: "Plain").location
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: plain, length: 0)]
        )
        XCTAssertTrue(rendered.attribute(.hiMarkdownCheckboxGlyph, at: 2, effectiveRange: nil) is MarkdownCheckboxGlyph)
    }

    func testTaskCheckboxGlyphUsesThemePaletteColors() throws {
        let source = "- [ ] Todo\n- [x] Done\nPlain"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let plain = (source as NSString).range(of: "Plain").location
        let rendered = renderer.render(source, width: 800, activeRanges: [NSRange(location: plain, length: 0)])
        let unchecked = try XCTUnwrap(rendered.attribute(
            .hiMarkdownCheckboxGlyph,
            at: 2,
            effectiveRange: nil
        ) as? MarkdownCheckboxGlyph)
        let checkedLocation = (source as NSString).range(of: "[x]").location
        let checked = try XCTUnwrap(rendered.attribute(
            .hiMarkdownCheckboxGlyph,
            at: checkedLocation,
            effectiveRange: nil
        ) as? MarkdownCheckboxGlyph)

        XCTAssertEqual(unchecked.color, palette.color(.secondaryText))
        XCTAssertEqual(checked.color, palette.color(.accent))
    }

    func testRendererStylesPlusTaskListItemAsTask() {
        let source = "+ [x] Done"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "Done").location
        let strikethrough = rendered.attribute(.strikethroughStyle, at: contentLocation, effectiveRange: nil) as? Int

        XCTAssertEqual(strikethrough, NSUnderlineStyle.single.rawValue)
    }

    func testRendererThemesCompletedTaskContentAsSecondaryText() {
        let source = "- [x] Done"
        let palette = ThemePalette(theme: .midnight)
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
        )
        let rendered = renderer.render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "Done").location
        let color = rendered.attribute(.foregroundColor, at: contentLocation, effectiveRange: nil) as? NSColor

        XCTAssertEqual(color, palette.color(.secondaryText))
    }

    func testRendererStylesIndentedTaskListItemAsTask() {
        let source = "  - [x] Done"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "Done").location
        let strikethrough = rendered.attribute(.strikethroughStyle, at: contentLocation, effectiveRange: nil) as? Int

        XCTAssertEqual(strikethrough, NSUnderlineStyle.single.rawValue)
    }

    func testRendererStrikesThroughCompletedTaskContent() {
        let source = "- [x] Done"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let contentLocation = (source as NSString).range(of: "Done").location
        let strikethrough = rendered.attribute(.strikethroughStyle, at: contentLocation, effectiveRange: nil) as? Int

        XCTAssertEqual(strikethrough, NSUnderlineStyle.single.rawValue)
    }
}
