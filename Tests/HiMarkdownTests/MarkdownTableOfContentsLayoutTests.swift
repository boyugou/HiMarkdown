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
    func testClickBesideContentsTitleDoesNotMoveTheInsertionPoint() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = "Intro paragraph.\n\n[toc]\n\n## Survey plan\n\nTake notes.\n\n## Next visit"
        let session = UUID()
        container.installDocumentSession(session)
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let insertion = NSRange(location: "Intro".utf16.count, length: 0)
        view.setSelectedRange(insertion)

        let rows = view.tableOfContentsRowDrawItems()
        let row = try XCTUnwrap(rows.last)
        let point = NSPoint(x: row.rect.maxX + 24, y: row.rect.midY)
        XCTAssertTrue(view.visibleRect.contains(point))
        XCTAssertNil(view.tableOfContentsHeadingLocation(forClickAt: point))
        let clip = container.scrollView.contentView
        let scrollOrigin = clip.bounds.origin
        func click(at target: NSPoint, count: Int = 1, modifiers: NSEvent.ModifierFlags = []) throws {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: .leftMouseDown, location: view.convert(target, to: nil), modifierFlags: modifiers,
                timestamp: 0, windowNumber: host.window.windowNumber, context: nil,
                eventNumber: 0, clickCount: count, pressure: 1
            ))
            view.mouseDown(with: event)
        }

        let older = WorkspaceRevealRequest(sessionID: session, destination: .heading("#survey-plan"))
        container.scheduleWorkspaceReveal(older)
        try click(at: point)
        XCTAssertFalse(older.isPending(for: session))
        XCTAssertFalse(container.resolveWorkspaceReveal())
        XCTAssertEqual(view.selectedRange(), insertion)
        XCTAssertEqual(clip.bounds.origin, scrollOrigin)

        let first = try XCTUnwrap(rows.first)
        let paddingPoints = [
            point,
            NSPoint(x: row.rect.minX - 8, y: row.rect.midY),
            NSPoint(x: view.visibleRect.minX + 2, y: row.rect.midY),
            NSPoint(x: view.visibleRect.maxX - 2, y: row.rect.midY),
            NSPoint(x: first.rect.midX, y: first.rect.minY - 2),
            NSPoint(x: row.rect.midX, y: row.rect.maxY + 2)
        ]
        for padding in paddingPoints {
            // Confirm the isolated window can handle the event without asking
            // AppKit to enter its mouse-tracking loop.
            guard view.handleTableOfContentsClick(at: padding, followsLinks: false) else {
                return XCTFail("Expected \(padding) inside the contents padding")
            }
            XCTAssertNil(view.tableOfContentsHeadingLocation(forClickAt: padding))
            try click(at: padding, count: 2)
            try click(at: padding, count: 3)
            try click(at: padding, modifiers: [.command])
            let menuEvent = try XCTUnwrap(NSEvent.mouseEvent(
                with: .rightMouseDown, location: view.convert(padding, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: host.window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1
            ))
            XCTAssertNil(view.menu(for: menuEvent))
            XCTAssertEqual(view.selectedRange(), insertion)
            XCTAssertEqual(clip.bounds.origin, scrollOrigin)
        }
        view.insertText("z", replacementRange: view.selectedRange())
        XCTAssertEqual(view.string, source.replacingOccurrences(of: "Intro", with: "Introz"))

        container.applyMarkdownRendering(preservingSelection: true)
        let nextVisit = try XCTUnwrap(view.tableOfContentsRowDrawItems().last)
        let link = NSPoint(x: nextVisit.rect.midX, y: nextVisit.rect.midY)
        try click(at: link)
        XCTAssertEqual(view.selectedRange(), NSRange(location: nextVisit.row.entry.sourceLocation, length: 0))
    }

    @MainActor
    func testHoverFollowsTheClickableContentsRowAndClearsOnExit() throws {
        let source = "# Coastal Survey\n\n*How we choose a low-tide window*\n\n[toc]\n\n## Survey plan\n\n## Compare counts\n\n## Field kit"
            + String(repeating: "\n\nA paragraph below the contents.", count: 20)
        for theme: EditorTheme in [.daylight, .midnight] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            host.container.renderSettings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: ThemePalette(theme: theme)
            )
            host.container.updateText(source)
            host.container.layoutSubtreeIfNeeded()
            host.container.finalizeDeferredWidthTracking()
            view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))
            let rows = view.tableOfContentsRowDrawItems()
            XCTAssertEqual(
                rows.map(\.row.entry.title),
                ["Coastal Survey", "Survey plan", "Compare counts", "Field kit"]
            )
            let plan = try XCTUnwrap(rows.dropFirst().first)
            let compare = try XCTUnwrap(rows.dropFirst(2).first)
            let selection = view.selectedRange()
            let captureRect = rows.reduce(NSRect.null) { $0.union($1.rect) }.insetBy(dx: -24, dy: -8)
            try captureAffordance(view, rect: captureRect, name: "contents-resting-\(theme.name.lowercased())")

            let settledRows = view.tableOfContentsRowDrawItems()
            XCTAssertEqual(settledRows.map(\.rect), rows.map(\.rect))
            let point = NSPoint(x: plan.rect.midX, y: plan.rect.midY)
            view.updateTrackingAreas()
            XCTAssertNotNil(view.tableOfContentsTrackingArea)
            let motion = try XCTUnwrap(NSEvent.mouseEvent(
                with: .mouseMoved, location: view.convert(point, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: host.window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 0, pressure: 0
            ))
            view.mouseMoved(with: motion)
            XCTAssertEqual(view.tableOfContentsPointerTarget, .link(plan.rect))
            XCTAssertEqual(view.tableOfContentsHoverRect, plan.rect)
            XCTAssertEqual(view.tableOfContentsHeadingLocation(forClickAt: point), plan.row.entry.sourceLocation)
            let titleRedraw = plan.rect.insetBy(dx: -2, dy: -2)
            XCTAssertTrue(view.tableOfContentsRowDrawItems(in: titleRedraw).contains { $0.rect == plan.rect })
            try captureAffordance(view, rect: titleRedraw, name: "contents-hover-title-\(theme.name.lowercased())")
            try captureAffordance(view, rect: captureRect, name: "contents-hover-\(theme.name.lowercased())")

            let clip = host.container.scrollView.contentView
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: clip.bounds.minY + plan.rect.height))
            view.refreshTableOfContentsHover()
            XCTAssertEqual(view.tableOfContentsHoverRect, compare.rect)
            let blankPoint = NSPoint(x: compare.rect.maxX + 20, y: compare.rect.midY)
            XCTAssertTrue(view.visibleRect.contains(blankPoint))
            view.updateTableOfContentsHover(windowPoint: view.convert(blankPoint, to: nil))
            XCTAssertNil(view.tableOfContentsHoverRect)
            XCTAssertNil(view.tableOfContentsHeadingLocation(forClickAt: blankPoint))
            XCTAssertEqual(view.tableOfContentsPointerTarget, .padding)
            XCTAssertTrue(view.handleTableOfContentsClick(at: blankPoint))
            view.updateTableOfContentsHover(windowPoint: nil)
            XCTAssertNil(view.tableOfContentsPointerTarget)
            XCTAssertNil(view.tableOfContentsHoverRect)
            XCTAssertEqual(view.selectedRange(), selection)
            XCTAssertEqual(view.string, source)
        }
    }

    @MainActor
    func testStationaryPointerPicksUpAnExpandedTitleAndClearsWhenWindowResigns() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.updateText("[toc]\n\n# Short")
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let initial = try XCTUnwrap(view.tableOfContentsRowDrawItems().first)
        let point = NSPoint(x: initial.rect.maxX + 20, y: initial.rect.midY)
        XCTAssertTrue(view.visibleRect.contains(point))
        let windowPoint = view.convert(point, to: nil)
        view.updateTableOfContentsHover(windowPoint: windowPoint)
        XCTAssertNil(view.tableOfContentsHoverRect)

        container.sourceTextStorage.replaceCharacters(
            in: NSRange(location: view.string.utf16.count, length: 0),
            with: " title with a longer ending"
        )
        container.applyMarkdownRendering(preservingSelection: true)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let expanded = try XCTUnwrap(view.tableOfContentsRowDrawItems().first)
        let stationaryPoint = view.convert(windowPoint, from: nil)
        XCTAssertTrue(expanded.rect.contains(stationaryPoint), "\(stationaryPoint) must be inside \(expanded.rect)")
        XCTAssertEqual(
            view.tableOfContentsHeadingLocation(forClickAt: stationaryPoint),
            expanded.row.entry.sourceLocation
        )
        XCTAssertFalse(container.isDeferringWidthTracking)
        XCTAssertEqual(view.tableOfContentsPointerInWindow, windowPoint)
        XCTAssertEqual(view.tableOfContentsHoverRect, expanded.rect)

        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: host.window)
        XCTAssertNil(view.tableOfContentsHoverRect)
        XCTAssertNil(view.tableOfContentsPointerInWindow)
    }

    @MainActor
    func testLongContentsTitleFitsItsLinkBounds() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let title = String(repeating: "海岸调查 — Tide window ", count: 8).trimmingCharacters(in: .whitespaces)
        host.container.updateText("[toc]\n\n## \(title)")
        host.container.layoutSubtreeIfNeeded()
        host.container.finalizeDeferredWidthTracking()
        view.layoutManager?.ensureLayout(for: try XCTUnwrap(view.textContainer))
        let row = try XCTUnwrap(view.tableOfContentsRowDrawItems().first)
        let fullWidth = (title as NSString).size(withAttributes: [.font: row.row.font]).width
        XCTAssertEqual(row.row.entry.title, title)
        XCTAssertLessThan(row.rect.width, fullWidth)
        XCTAssertLessThanOrEqual(row.rect.maxX, view.bounds.maxX)
        let point = NSPoint(x: row.rect.maxX - 4, y: row.rect.midY)
        XCTAssertEqual(view.tableOfContentsHeadingLocation(forClickAt: point), row.row.entry.sourceLocation)
        view.updateTableOfContentsHover(windowPoint: view.convert(point, to: nil))
        try captureAffordance(view, rect: row.rect.insetBy(dx: -16, dy: -8), name: "contents-long-title")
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
        let glyph = try XCTUnwrap(storage.attribute(
            .hiMarkdownTableOfContents,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownTableOfContentsGlyph)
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
        ts.enumerateAttribute(.hiMarkdownTableOfContents, in: NSRange(
            location: 0,
            length: ts.length
        )) { value, range, stop in
            if let g = value as? MarkdownTableOfContentsGlyph {
                glyph = g; carrierLocation = range.location; stop.pointee = true
            }
        }
        let g = try XCTUnwrap(glyph, "[toc] should install a contents glyph")
        XCTAssertEqual(g.entries.count, count)

        // The reserved line fragment — height equals the list height.
        let lm = try XCTUnwrap(textView.layoutManager)
        let glyphRange = lm.glyphRange(
            forCharacterRange: NSRange(location: carrierLocation, length: 1),
            actualCharacterRange: nil
        )
        var line = lm.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        line.origin.x += textView.textContainerOrigin.x
        line.origin.y += textView.textContainerOrigin.y
        XCTAssertEqual(
            line.height,
            g.drawSize.height,
            accuracy: 0.5,
            "carrier line must reserve exactly the TOC list height"
        )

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
        XCTAssertEqual(items.map(\.row.entry.title), ["Alpha", "Beta", "Gamma"])
        XCTAssertLessThan(items[0].rect.minX, items[1].rect.minX, "level-2 indents past level-1")
        XCTAssertLessThan(items[1].rect.minX, items[2].rect.minX, "level-3 indents past level-2")

        let beta = items[1]
        let hit = textView.tableOfContentsHeadingLocation(forClickAt: NSPoint(x: beta.rect.midX, y: beta.rect.midY))
        XCTAssertEqual(
            hit,
            (source as NSString).range(of: "## Beta").location,
            "clicking the Beta row resolves to its heading"
        )
    }
}
