import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownTableSearchExperienceTests: XCTestCase {
    func testSearchRevealsTheMatchedTableRowBeforeScrollingOrReplacing() throws {
        let rows = ["| Name | Value |", "| --- | --- |"] + (1...12).map { "| Row \($0) | Item \($0) |" }
        let prefix = (1...42).map { "Earlier paragraph \($0)." }.joined(separator: "\n\n") + "\n\n"
        let suffix = "\n\nAfter the table.\n\nLast paragraph."
        for tableRows in [rows, Array(rows.dropFirst()), rows.map { "> " + $0 }] {
            let source = prefix + tableRows.joined(separator: "\n") + suffix
            let host = makeMarkdownTextViewFocusedEditor()
            host.window.setContentSize(NSSize(width: 590, height: 260))
            let container = host.container
            let view = container.textView
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            view.delegate = coordinator
            defer { withExtendedLifetime(coordinator) {} }
            container.layoutSubtreeIfNeeded()
            container.updateText(source)
            view.setSelectedRange(NSRange(location: 0, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)
            let match = (source as NSString).range(of: "Item 12")
            XCTAssertNotNil(view.frozenTableBlock(containing: match.location))

            container.scrollToRange(match, selectsRange: true)

            XCTAssertEqual(view.selectedRange(), match)
            XCTAssertNil(view.frozenTableBlock(containing: match.location))
            XCTAssertTrue(view.tableToolbar?.isHidden ?? true)
            let layout = try XCTUnwrap(view.layoutManager)
            let textContainer = try XCTUnwrap(view.textContainer)
            let glyphs = layout.glyphRange(forCharacterRange: match, actualCharacterRange: nil)
            let bounds = layout.boundingRect(forGlyphRange: glyphs, in: textContainer)
                .offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
            XCTAssertTrue(view.visibleRect.intersects(bounds), "Match \(bounds) is outside \(view.visibleRect)")

            let after = (source as NSString).range(of: "After the table")
            container.scrollToRange(after, selectsRange: true)
            XCTAssertEqual(view.selectedRange(), after)
            XCTAssertNotNil(
                view.frozenTableBlock(containing: match.location),
                "Moving past the match restores the grid"
            )
            container.scrollToRange(match, selectsRange: true)
            view.insertText("Updated", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, source.replacingOccurrences(of: "Item 12", with: "Updated"))
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertNil(
                view.frozenTableBlock(containing: match.location),
                "The replacement caret must stay in visible source"
            )
            view.insertText("!", replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(view.string, source.replacingOccurrences(of: "Item 12", with: "Updated!"))
        }
    }

    func testExactMatchRefreshesTheTableBeforeScrollingAfterAnEdit() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "Earlier paragraph.\n\n| A | B |\n| --- | --- |\n| needle | Two |\n\nAfter."
        container.updateText(source)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        view.insertText("New ", replacementRange: view.selectedRange())
        XCTAssertNotEqual(container.lastRenderedTextVersion, container.textVersion)
        let match = (view.string as NSString).range(of: "needle")
        XCTAssertNotNil(view.frozenTableBlock(containing: match.location))

        // The native finder assigns the exact range before measuring it.
        view.setSelectedRange(match)

        XCTAssertNil(view.frozenTableBlock(containing: match.location))
        XCTAssertEqual(container.lastRenderedTextVersion, container.textVersion)
        XCTAssertEqual(view.selectedRange(), match)
        XCTAssertEqual(view.string, "New " + source)
    }

    func testExactRangeAcrossTwoTablesRevealsBothTableEndpoints() throws {
        let tableA = "| A | B |\n| --- | --- |\n| First intact row | 1 |\n| Start | 2 |"
        let tableB = "> | End | Notes |\n> | --- | --- |\n> | Second intact row | 3 |"
        let source = "Before.\n\n" + tableA + "\n\nBetween.\n\n" + tableB + "\n\nAfter."
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.updateText(source)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let ns = source as NSString
        let first = ns.range(of: "First intact row").location
        let second = ns.range(of: "Second intact row").location
        XCTAssertNotNil(view.frozenTableBlock(containing: first))
        XCTAssertNotNil(view.frozenTableBlock(containing: second))

        let selection = NSUnionRange(ns.range(of: "Start"), ns.range(of: "End"))
        view.setSelectedRange(selection)

        XCTAssertEqual(view.selectedRange(), selection)
        let storage = try XCTUnwrap(view.textStorage)
        for index in [first, second] {
            XCTAssertNil(view.frozenTableBlock(containing: index))
            XCTAssertNotNil(storage.attribute(.hiMarkdownLiteralTable, at: index, effectiveRange: nil))
            XCTAssertGreaterThan(
                (storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont)?.pointSize ?? 0,
                10
            )
        }
    }

    func testQuotedTableMatchIncludesVisibleLiteralSyntax() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "Before.\n\n> | Name | Value |\n> | --- | --- |\n> | Item | $x$ |\n\nAfter."
        container.updateText(source)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let ns = source as NSString
        let match = ns.range(of: ">")
        let math = ns.range(of: "$x$")
        XCTAssertNotNil(view.frozenTableBlock(containing: match.location))

        view.setSelectedRange(match)
        let storage = try XCTUnwrap(view.textStorage)
        let font = try XCTUnwrap(storage.attribute(.font, at: match.location, effectiveRange: nil) as? NSFont)
        let foreground = try XCTUnwrap(storage.attribute(
            .foregroundColor,
            at: match.location,
            effectiveRange: nil
        ) as? NSColor)
        XCTAssertGreaterThan(font.pointSize, 10)
        XCTAssertGreaterThan(foreground.alphaComponent, 0.5)
        XCTAssertNil(storage.attribute(.hiMarkdownInlineImageGlyph, at: math.location, effectiveRange: nil))
        let snapshot = container.lastRenderedSnapshot

        view.setSelectedRange(math)
        XCTAssertEqual(view.selectedRange(), math)
        XCTAssertEqual(
            container.lastRenderedSnapshot?.activeRanges,
            snapshot?.activeRanges,
            "The literal presentation is stable between matches in the same table"
        )
    }
}
