import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Geometry guard for the rendered `[toc]` heading list. The regression: rows
/// were anchored to the carrier glyph's bounding box instead of its line
/// fragment. `applyTableOfContents` reserves the list height with a tall clear
/// font whose ink bounds overshoot the clamped line — an overshoot that grows
/// with the font size — so a many-heading TOC scattered its rows far outside the
/// reserved region and all but one row vanished. These lay out the real editor
/// stack and assert every row stays inside the reserved carrier line.
final class MarkdownTableOfContentsLayoutTests: XCTestCase {
    @MainActor
    func testClickBeforeDebouncedRenderNavigatesToTheCurrentHeadingOffset() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "[toc]\n\n# Alpha\n\nBody text.\n\n## Beta\n\nMore text."
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        let row = try XCTUnwrap(view.tableOfContentsRowDrawItems().last)
        let point = NSPoint(x: row.rect.midX, y: row.rect.midY)
        let oldLocation = (source as NSString).range(of: "## Beta").location
        XCTAssertEqual(view.tableOfContentsHeadingLocation(forClickAt: point), oldLocation)
        let insertion = "An inserted paragraph.\n\n"
        container.sourceTextStorage.replaceCharacters(in: NSRange(location: oldLocation, length: 0), with: insertion)
        XCTAssertNotEqual(container.lastRenderedTextVersion, container.textVersion)

        XCTAssertTrue(view.handleTableOfContentsClick(at: point))
        XCTAssertEqual(view.selectedRange(), NSRange(location: oldLocation + insertion.utf16.count, length: 0))
        XCTAssertEqual(container.lastRenderedTextVersion, container.textVersion)
    }

    @MainActor
    func testHeadingEditsRefreshDistantTOCAndHeadingOffsets() throws {
        var source = "[toc]\n\n" + String(repeating: "Body text.\n\n", count: 500) + "# Alpha\n\n# Beta"
        let editor = makeMarkdownTextViewFocusedEditor()
        let coordinator = MarkdownEditorCoordinator(text: Binding(get: { source }, set: { source = $0 }))
        let view = editor.container.textView
        view.delegate = coordinator
        editor.container.updateText(source)
        editor.container.applyMarkdownRendering(preservingSelection: true)

        let alpha = (source as NSString).range(of: "Alpha")
        view.insertText("Longer title", replacementRange: alpha)
        editor.container.applyMarkdownRendering(preservingSelection: true)
        let storage = try XCTUnwrap(view.textStorage)
        let glyph = try XCTUnwrap(storage.attribute(.hiMarkdownTableOfContents, at: 0, effectiveRange: nil) as? MarkdownTableOfContentsGlyph)
        XCTAssertEqual(glyph.entries.map(\.title), ["Longer title", "Beta"])
        XCTAssertEqual(glyph.entries.last?.sourceLocation, (source as NSString).range(of: "# Beta").location)
        withExtendedLifetime(coordinator) {}
    }
    /// A `[toc]` followed by `count` `## ` headings, enough that the old
    /// bounding-box overshoot (font size ~= list height) pushes rows off the line.
    private func manyHeadingSource(count: Int) -> String {
        var lines = ["[toc]", ""]
        for i in 1...count {
            lines.append("## Section \(i)")
            lines.append("")
            lines.append("Body paragraph \(i).")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    @MainActor
    private func layOutContainer(_ source: String) throws -> MarkdownTextView {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 800, height: 1600))
        let textView = container.textView
        textView.frame = NSRect(x: 0, y: 0, width: 800, height: 1600)
        textView.textContainer?.size = NSSize(width: 740, height: 1_000_000)
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        textView.layoutManager?.ensureLayout(for: try XCTUnwrap(textView.textContainer))
        return textView
    }

    @MainActor
    func testEveryTOCRowStaysInsideReservedCarrierLine() throws {
        let count = 24
        let textView = try layOutContainer(manyHeadingSource(count: count))
        let ts = try XCTUnwrap(textView.textStorage)

        var glyph: MarkdownTableOfContentsGlyph?
        var carrierLocation = 0
        ts.enumerateAttribute(.hiMarkdownTableOfContents, in: NSRange(location: 0, length: ts.length)) { value, range, stop in
            if let g = value as? MarkdownTableOfContentsGlyph { glyph = g; carrierLocation = range.location; stop.pointee = true }
        }
        let g = try XCTUnwrap(glyph, "[toc] should install a contents glyph")
        XCTAssertEqual(g.entries.count, count)

        // The reserved line fragment — height equals the list height.
        let lm = try XCTUnwrap(textView.layoutManager)
        let glyphRange = lm.glyphRange(forCharacterRange: NSRange(location: carrierLocation, length: 1), actualCharacterRange: nil)
        var line = lm.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        line.origin.x += textView.textContainerOrigin.x
        line.origin.y += textView.textContainerOrigin.y
        XCTAssertEqual(line.height, g.drawSize.height, accuracy: 0.5, "carrier line must reserve exactly the TOC list height")

        let items = textView.tableOfContentsRowDrawItems()
        XCTAssertEqual(items.count, count, "one row per heading")
        for (index, item) in items.enumerated() {
            XCTAssertGreaterThanOrEqual(item.rect.minY, line.minY - 0.5, "row \(index) starts above the reserved line")
            XCTAssertLessThanOrEqual(item.rect.maxY, line.maxY + 0.5, "row \(index) ends below the reserved line")
            if index > 0 {
                XCTAssertGreaterThan(item.rect.minY, items[index - 1].rect.minY, "rows stack top to bottom")
            }
        }
    }

    @MainActor
    func testTOCRowsIndentByHeadingLevelAndHitTestResolvesHeading() throws {
        let source = "[toc]\n\n# Alpha\n\ntext\n\n## Beta\n\nmore\n\n### Gamma\n\nend"
        let textView = try layOutContainer(source)
        let items = textView.tableOfContentsRowDrawItems()
        XCTAssertEqual(items.map(\.entry.title), ["Alpha", "Beta", "Gamma"])
        XCTAssertLessThan(items[0].rect.minX, items[1].rect.minX, "level-2 indents past level-1")
        XCTAssertLessThan(items[1].rect.minX, items[2].rect.minX, "level-3 indents past level-2")

        let beta = items[1]
        let hit = textView.tableOfContentsHeadingLocation(forClickAt: NSPoint(x: beta.rect.midX, y: beta.rect.midY))
        XCTAssertEqual(hit, (source as NSString).range(of: "## Beta").location, "clicking the Beta row resolves to its heading")
    }
}
