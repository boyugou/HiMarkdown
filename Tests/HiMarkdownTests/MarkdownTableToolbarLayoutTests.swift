import AppKit
import MarkdownRender
import XCTest
@testable import HiMarkdown

/// Keep geometry measurement out of the native layout pass during selection
/// changes, and verify the table commands remain available through resizing.
final class MarkdownTableToolbarLayoutTests: XCTestCase {
    @MainActor
    func testToolbarForTheFirstGridFitsInTheTopInset() async throws {
        for (source, carrier) in [("| Item | Value |\n| --- | --- |\n| One | 1 |", 0),
                                  ("> | Item | Value |\n> | --- | --- |\n> | One | 1 |", 2)] {
            let host = makeMarkdownTextViewFocusedEditor()
            let container = host.container
            let view = container.textView
            host.window.layoutIfNeeded()
            container.updateText(source)
            container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertTrue(view.openTableCellEditor(carrierLocation: carrier, displayRow: 1, displayColumn: 0))
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }

            let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier)).rect
            let toolbar = try XCTUnwrap(view.tableToolbar)
            XCTAssertFalse(toolbar.isHidden)
            XCTAssertGreaterThanOrEqual(toolbar.frame.minY, view.bounds.minY)
            XCTAssertLessThanOrEqual(toolbar.frame.maxY, grid.minY - 4)
            let header = try XCTUnwrap(view.makeTableCellContext(
                carrierLocation: carrier,
                displayRow: 0,
                displayColumn: 0
            ))
            XCTAssertFalse(toolbar.frame.contains(NSPoint(x: header.cellFrame.midX, y: header.cellFrame.midY)))
        }
    }

    @MainActor
    func testToolbarClearsWhenTheEditorChangesDocument() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let source = "Before\n\n| A | B |\n| --- | --- |\n| One | Two |\n\nAfter"
        let session = UUID()
        container.installDocumentSession(session)
        container.updateText(source)
        view.setSelectedRange(NSRange(location: (source as NSString).range(of: "One").location, length: 0))
        view.updateTableToolbar()
        let toolbar = try XCTUnwrap(view.tableToolbar)
        XCTAssertFalse(toolbar.isHidden)
        XCTAssertTrue(container.tableContextAvailable)

        container.installDocumentSession(session)
        XCTAssertFalse(toolbar.isHidden)

        container.installDocumentSession(UUID())
        container.updateTextDeferringRender(source)
        XCTAssertTrue(toolbar.isHidden, "an identical document has its own table interaction")
        XCTAssertFalse(container.tableContextAvailable)
        var incomingAvailability: Bool?
        container.tableContextAvailabilityChanged = { incomingAvailability = $0 }
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertEqual(incomingAvailability, false)

        view.setSelectedRange(NSRange(location: (source as NSString).range(of: "One").location, length: 0))
        view.updateTableToolbar()
        XCTAssertFalse(toolbar.isHidden)
        container.updateTextDeferringRender("")
        container.sourceCodeMode = true
        XCTAssertTrue(toolbar.isHidden, "replacing the source clears the toolbar without waiting for typing")
        XCTAssertFalse(container.tableContextAvailable)
    }

    @MainActor
    func testFittingWidthDoesNotForceLayoutPass() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        window.contentView = host

        let toolbar = MarkdownTableToolbar(frame: .zero)
        host.addSubview(toolbar)
        host.layoutSubtreeIfNeeded()

        // Dirty the toolbar's layout, then measure. A forced `layoutSubtreeIfNeeded()`
        // would service and clear `needsLayout`; the cached width getter leaves it set.
        toolbar.needsLayout = true
        _ = toolbar.fittingWidth()
        XCTAssertTrue(toolbar.needsLayout, "fittingWidth() must not force a layout pass")
    }

    @MainActor
    func testFittingWidthKnownWithoutWindowMatchesLaidOutStrip() {
        // A freshly built strip, never in a window and never laid out, already
        // reports its width — proving the measurement does not depend on a layout
        // pass — and the value matches an in-window, laid-out strip.
        let fresh = MarkdownTableToolbar(frame: .zero)
        XCTAssertGreaterThan(fresh.fittingWidth(), 0)
        XCTAssertEqual(fresh.frame.width, fresh.fittingWidth(), accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(fresh.frame.height, 28)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        window.contentView = host
        let laidOut = MarkdownTableToolbar(frame: .zero)
        host.addSubview(laidOut)
        host.layoutSubtreeIfNeeded()

        XCTAssertEqual(fresh.fittingWidth(), laidOut.fittingWidth(), accuracy: 0.5)
    }

    @MainActor
    func testTableActionsStayReachableWhenTheToolbarShrinks() throws {
        let toolbar = MarkdownTableToolbar(frame: .zero)
        let regularViewport = NSRect(x: 0, y: 0, width: 620, height: 200)
        let narrowViewport = NSRect(x: 149, y: 0, width: 108, height: 200)
        let anchor = MarkdownTableToolbar.Anchor(
            table: NSRect(x: 150, y: 46, width: 130, height: 90),
            textColumnRight: 280, activeRow: nil, topInsetStart: 0
        )
        let allIDs = Set(AppCommandDefinition.tableCommands.map(\.id))
        toolbar.position(anchor: anchor, within: regularViewport)
        let regularButtons = toolbar.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }
        let direct = regularButtons.filter { $0.identifier?.rawValue != "table-actions" }
        XCTAssertEqual(direct.count, 4)
        for button in direct {
            let command = try XCTUnwrap(
                AppCommandDefinition.tableCommands
                    .first { $0.id == button.identifier?.rawValue }
            )
            XCTAssertEqual(button.accessibilityLabel(), command.accessibilityLabel)
            XCTAssertEqual(button.toolTip, command.helpText)
        }
        let regularMenu = toolbar.makeActionsMenu().items.compactMap { $0.representedObject as? String }
        XCTAssertEqual(Set(regularMenu).union(direct.compactMap { $0.identifier?.rawValue }), allIDs)
        XCTAssertTrue(Set(regularMenu).isDisjoint(with: direct.compactMap { $0.identifier?.rawValue }))

        toolbar.updateViewport(narrowViewport)
        toolbar.layoutSubtreeIfNeeded()
        let visible = toolbar.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }
        XCTAssertEqual(visible.compactMap { $0.identifier?.rawValue }, ["table-actions"])
        XCTAssertTrue(narrowViewport.contains(toolbar.frame))
        XCTAssertTrue(toolbar.bounds.contains(try XCTUnwrap(visible.first).frame))
        XCTAssertEqual(Set(toolbar.makeActionsMenu().items.compactMap { $0.representedObject as? String }), allIDs)
        try captureAffordance(toolbar, rect: toolbar.bounds, name: "table-toolbar-narrow")

        toolbar.updateViewport(regularViewport)
        XCTAssertEqual(toolbar.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }.count, 5)
    }

    @MainActor
    func testToolbarBesideAProseAdjacentTableUsesOnlyTheMargin() throws {
        let toolbar = MarkdownTableToolbar(frame: .zero)
        let grid = NSRect(x: 48, y: 160, width: 280, height: 320)
        let row = NSRect(x: grid.minX, y: 370, width: grid.width, height: 30)
        let anchor = MarkdownTableToolbar.Anchor(
            table: grid, textColumnRight: grid.maxX + 5, activeRow: row, topInsetStart: nil
        )
        let narrowEditor = NSRect(x: 0, y: 0, width: 380, height: 500)
        toolbar.position(anchor: anchor, within: narrowEditor)

        XCTAssertFalse(toolbar.isHidden)
        XCTAssertGreaterThan(toolbar.frame.minX, anchor.textColumnRight)
        XCTAssertEqual(toolbar.frame.midY, row.midY, accuracy: 0.01)
        XCTAssertTrue(narrowEditor.contains(toolbar.frame))
        XCTAssertEqual(toolbar.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }.count, 1)
        let actions = Set(toolbar.makeActionsMenu().items.compactMap { $0.representedObject as? String })
        XCTAssertEqual(actions, Set(AppCommandDefinition.tableCommands.map(\.id)))

        toolbar.updateViewport(NSRect(x: 0, y: 0, width: 350, height: 500))
        XCTAssertTrue(toolbar.isHidden, "A collapsed gutter cannot cover the document")
        toolbar.updateViewport(NSRect(x: 0, y: 0, width: 380, height: 350))
        XCTAssertTrue(toolbar.isHidden, "The toolbar must not look like it acts on a different row")
        toolbar.updateViewport(narrowEditor)
        XCTAssertFalse(toolbar.isHidden)
        toolbar.clearAnchor()
        toolbar.updateViewport(narrowEditor)
        XCTAssertTrue(toolbar.isHidden, "Scrolling must not revive a dismissed context")
    }

    @MainActor
    func testEditingALowerRowKeepsThePrecedingParagraphUnobstructed() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let intro = "Paragraph before the grid."
        let table = "| Station | Observation | Count |"
        let source = "# Table workflow\n\n" + intro + "\n\n" + table
            + "\n| --- | --- | ---: |\n| North pool | Calibrated | 8 |"
            + "\n| A long location name | This longer note wraps when the window is narrow. | 17 |"
            + "\n| Outer ledge | Check the spare camera. | 9 |"
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 280,
            centersTextColumn: true,
            usesFullWidth: false
        ))
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()

        let carrier = (source as NSString).range(of: table).location
        let paragraph = (source as NSString).range(of: intro)
        let layout = try XCTUnwrap(view.layoutManager)
        let containerLayout = try XCTUnwrap(view.textContainer)
        let preceding = layout.boundingRect(
            forGlyphRange: layout.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil),
            in: containerLayout
        ).offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)

        XCTAssertTrue(view.openTableCellEditor(carrierLocation: carrier, displayRow: 2, displayColumn: 1))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let toolbar = try XCTUnwrap(view.tableToolbar)
        XCTAssertFalse(toolbar.isHidden)
        XCTAssertFalse(toolbar.frame.intersects(preceding))
        XCTAssertEqual(toolbar.frame.midY, field.frame.midY, accuracy: 1)
        XCTAssertTrue(container.tableContextAvailable)
    }

    @MainActor
    func testAConstrainedGutterKeepsKeyboardFocusOnVisibleControls() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        let toolbar = MarkdownTableToolbar(frame: .zero)
        view.addSubview(toolbar)
        let anchor = MarkdownTableToolbar.Anchor(
            table: NSRect(x: 48, y: 70, width: 270, height: 180),
            textColumnRight: 320, activeRow: nil, topInsetStart: nil
        )
        toolbar.position(anchor: anchor, within: NSRect(x: 0, y: 0, width: 620, height: 400))
        let buttons = toolbar.subviews.compactMap { $0 as? NSButton }
        let direct = try XCTUnwrap(buttons.first { $0.identifier?.rawValue == "table-align-column-left" })
        let menu = try XCTUnwrap(buttons.first { $0.identifier?.rawValue == "table-actions" })
        XCTAssertTrue(host.window.makeFirstResponder(direct))

        toolbar.updateViewport(NSRect(x: 0, y: 0, width: 367, height: 400))
        XCTAssertTrue(host.window.firstResponder === menu)

        toolbar.updateViewport(NSRect(x: 0, y: 0, width: 342, height: 400))
        XCTAssertTrue(toolbar.isHidden)
        XCTAssertTrue(host.window.firstResponder === view)
    }

    @MainActor
    func testToolbarStaysLegibleWithAnIndependentlyThemedCodeSurface() throws {
        let toolbar = MarkdownTableToolbar(frame: .zero)
        let theme = EditorTheme(id: UUID(), name: "High Contrast Code", prefersDarkAppearance: false, colors: [
            "background": "#FFFFFF", "text": "#16181B", "codeBackground": "#141518", "codeText": "#FFFFFF"
        ])
        toolbar.updatePalette(ThemePalette(theme: theme))
        let fill = try XCTUnwrap(
            toolbar.layer?.backgroundColor
                .flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
        )
        let button = try XCTUnwrap(toolbar.subviews.compactMap { $0 as? NSButton }.first)
        let ink = try XCTUnwrap(button.contentTintColor?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(fill.redComponent - ink.redComponent, 0.5)
    }

    @MainActor
    func testSourceToolbarFollowsTheTableAfterTheColumnWidthSettles() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        let source = String(repeating: "A long paragraph before the table. ", count: 11)
            + "\n\n| Key | Value |\n| --- | --- |\n| Example | 1 |"
        container.sourceCodeMode = true
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let originalWidth = try XCTUnwrap(view.textContainer).size.width
        view.setSelectedRange(NSRange(location: (source as NSString).range(of: "Example").location, length: 0))
        view.updateTableToolbar()
        let toolbar = try XCTUnwrap(view.tableToolbar)
        XCTAssertFalse(toolbar.isHidden)
        let previous = toolbar.frame

        // Narrow the editor's text column at finalization, without relying
        // on the offscreen window to resize an NSClipView's document frame.
        container.isDeferringWidthTracking = true
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 220, centersTextColumn: true, usesFullWidth: false
        ))
        container.finalizeDeferredWidthTracking()
        XCTAssertLessThan(try XCTUnwrap(view.textContainer).size.width, originalWidth)
        let settled = toolbar.frame
        XCTAssertFalse(toolbar.isHidden)
        XCTAssertNotEqual(settled, previous)
        view.updateTableToolbar()
        XCTAssertEqual(toolbar.frame, settled, "the settled toolbar is already anchored to the table in its new column")
    }

    @MainActor
    func testThemeAndOverflowCommandKeepTheActiveCellAsTheirTarget() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .daylight)
        )
        container.updateText("| Key | Value |\n| --- | --- |\n| Old | 1 |\n| Other | 2 |\n\nAfter.")
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let toolbar = try XCTUnwrap(view.tableToolbar)
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.selectAll(nil)
        input.insertText("Draft", replacementRange: input.selectedRange())
        let daylight = try XCTUnwrap(toolbar.layer?.backgroundColor)
        let crop = toolbar.frame.insetBy(dx: -8, dy: -4)
        try captureAffordance(view, rect: crop, name: "table-toolbar-daylight")

        container.renderSettings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            palette: ThemePalette(theme: .midnight)
        )
        let midnight = try XCTUnwrap(toolbar.layer?.backgroundColor)
        XCTAssertNotEqual(daylight, midnight)
        XCTAssertTrue(toolbar.effectiveAppearance.isDark)
        XCTAssertTrue(view.activeTableCellField === field)
        XCTAssertEqual(input.string, "Draft")
        try captureAffordance(view, rect: crop, name: "table-toolbar-midnight")
        let menu = toolbar.makeActionsMenu()
        let insert = try XCTUnwrap(menu.items.first { ($0.representedObject as? String) == "table-insert-row-above" })
        XCTAssertEqual(insert.title, L("Insert Row Above"))
        XCTAssertTrue(host.window.firstResponder === input)
        let before = "toolbar hidden \(toolbar.isHidden), key window \(String(describing: NSApp.keyWindow)), target \(insert.target === toolbar)"
        _ = insert.target?.perform(insert.action, with: insert)
        XCTAssertTrue(view.string.contains("Draft"), "\(before), text \(view.string.debugDescription)")
        let lines = view.string.components(separatedBy: "\n")
        let savedRow = try XCTUnwrap(lines.firstIndex { $0.contains("Draft") })
        XCTAssertEqual(savedRow, 3)
        XCTAssertTrue(lines[2].contains("|"))
        XCTAssertFalse(lines[2].contains("Draft"))
    }

    /// A button used to permanently `refusesFirstResponder`, which kept the
    /// editor focused on a click (so the notification's `isActiveEditor` gate
    /// passed) but also made every toolbar button unreachable via Tab under
    /// Full Keyboard Access. The fix lets a button become first responder —
    /// so Tab can reach it — and instead restores the text view as first
    /// responder from inside the action itself, before the command posts.
    @MainActor
    func testButtonActivationRestoresTextViewAsFirstResponderBeforePostingCommand() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        window.contentView = textView
        window.makeFirstResponder(textView)

        let toolbar = MarkdownTableToolbar(frame: .zero)
        textView.addSubview(toolbar)

        let button = try XCTUnwrap(toolbar.subviews.compactMap { $0 as? NSButton }.first)

        XCTAssertTrue(button.acceptsFirstResponder, "a toolbar button must be Tab-reachable under Full Keyboard Access")

        // Simulate Tab landing on the button, then Space/Return activating it.
        XCTAssertTrue(window.makeFirstResponder(button))
        XCTAssertTrue(window.firstResponder === button)

        let posted = expectation(forNotification: .alignHiMarkdownTableColumnLeft, object: nil)

        _ = button.target?.perform(button.action, with: button)

        XCTAssertTrue(
            window.firstResponder === textView,
            "first responder must be handed back to the text view before the command posts"
        )
        wait(for: [posted], timeout: 10)
    }
}
