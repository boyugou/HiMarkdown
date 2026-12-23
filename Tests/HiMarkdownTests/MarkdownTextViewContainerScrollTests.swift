import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Scroll-position behaviors that need a real window with a scrollable (taller
/// than the viewport) document: structural edits must not yank the viewport,
/// and outline navigation should anchor its target near the top.
final class MarkdownTextViewContainerScrollTests: XCTestCase {
    @MainActor
    private func readingPositionFixture() async throws -> (MarkdownTextViewFocusedEditor, String, Int) {
        let body = String(repeating: "Text whose lines wrap differently at narrow widths. ", count: 6)
        let source = (1...38).map { "## Section \($0)\n\n\(body)" }.joined(separator: "\n\n")
        let host = await modeToggleEditor(source)
        let location = (source as NSString).range(of: "Section 19").location
        let lineY = try documentLineTop(at: location, in: host.container.textView)
        let clip = host.container.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: lineY + 2))
        XCTAssertGreaterThan(clip.bounds.minY, clip.bounds.height, "the insertion point is offscreen")
        XCTAssertEqual(clip.bounds.minY, lineY + 2, accuracy: 1)
        return (host, source, location)
    }

    @MainActor
    private func modeToggleEditor(_ source: String) async -> MarkdownTextViewFocusedEditor {
        let host = makeMarkdownTextViewFocusedEditor()
        host.window.setContentSize(NSSize(width: 760, height: 280))
        host.container.scrollView.scrollerStyle = .overlay
        host.container.layoutSubtreeIfNeeded()
        host.container.updateText(source)
        host.container.textView.setSelectedRange(NSRange(location: 0, length: 0))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        host.container.applyMarkdownRendering(preservingSelection: true)
        host.container.ensureFullDocumentLayout()
        return host
    }

    @MainActor
    private func documentLineTop(at location: Int, in view: MarkdownTextView) throws -> CGFloat {
        let manager = try XCTUnwrap(view.layoutManager)
        manager.ensureLayout(forCharacterRange: NSRange(location: location, length: 1))
        let glyph = manager.glyphIndexForCharacter(at: location)
        return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + view.textContainerOrigin.y
    }

    /// TextKit reports a shorter document until restyled text is laid out again.
    @MainActor
    func testThePageReturnsWhenTheDocumentWasShorterForAMoment() async throws {
        let (host, _, _) = try await readingPositionFixture()
        let view = host.container.textView
        let clip = host.container.scrollView.contentView
        let position = clip.bounds.minY
        let whole = view.frame.size
        let short = NSSize(width: whole.width, height: clip.bounds.height + 40)

        view.setFrameSize(short)
        XCTAssertLessThan(clip.bounds.minY, 60)
        view.setFrameSize(whole)
        XCTAssertEqual(clip.bounds.minY, position, accuracy: 0.5)

        view.setFrameSize(short)
        clip.scroll(to: NSPoint(x: 0, y: 12))
        view.setFrameSize(whole)
        XCTAssertEqual(clip.bounds.minY, 12, accuracy: 0.5, "a position chosen in the meantime stays")
    }

    /// On a slow Mac, the render that a moved caret asks for comes after the click in the cell. The text
    /// that it restyles can be laid out by the render, by the opening of the cell, or at a later time.
    @MainActor
    func testLayoutWhileATableCellOpensLeavesThePageInPlace() async throws {
        let text = String(repeating: "A phrase with several words. ", count: 160) + "End."
        let table = "| Name | Value |\n| --- | --- |\n| \(text) | 1 |\n\nAfter."
        // AppKit follows a caret in the line of the table in another way than one that is out of sight.
        for (source, caret) in [("Above.\n\n" + table, 3), (table, 0)] {
            for (renders, restyles) in [(true, false), (true, true), (false, true), (false, false)] {
                try await openTallCell(in: source, caret: caret, renders: renders, restyles: restyles)
            }
        }
    }

    @MainActor
    private func openTallCell(in source: String, caret: Int, renders: Bool, restyles: Bool) async throws {
        let context = "caret at \(caret), before opening: render \(renders), new layout \(restyles)"
        let host = await modeToggleEditor(source)
        let view = host.container.textView
        let clip = host.container.scrollView.contentView
        let carrier = (source as NSString).range(of: "| Name").location
        func currentCell() throws -> NSRect {
            try XCTUnwrap(view.makeTableCellContext(carrierLocation: carrier, displayRow: 1, displayColumn: 0))
                .cellFrame
        }
        let cell = try currentCell()
        XCTAssertGreaterThan(cell.height, clip.bounds.height * 2)
        view.setSelectedRange(NSRange(location: caret, length: 0))
        clip.scroll(to: NSPoint(x: 0, y: cell.maxY - clip.bounds.height + 12))
        // The text above the table can get another height when the caret leaves it.
        let distance = cell.minY - clip.bounds.minY

        XCTAssertTrue(view.handleTableCellClick(at: NSPoint(x: cell.minX + 20, y: cell.maxY - 14)), context)
        if renders { host.container.applyMarkdownRendering(preservingSelection: true) }
        if restyles { try discardLayout(of: view) }
        for _ in 0..<3 {
            await withCheckedContinuation { next in DispatchQueue.main.async { next.resume() } }
        }
        XCTAssertNotNil(view.activeTableCellField, context)
        XCTAssertEqual(try currentCell().minY - clip.bounds.minY, distance, accuracy: 1, context)

        host.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertEqual(try currentCell().minY - clip.bounds.minY, distance, accuracy: 1, context)
        try discardLayout(of: view)
        host.container.ensureFullDocumentLayout()
        XCTAssertEqual(try currentCell().minY - clip.bounds.minY, distance, accuracy: 1, context)

        host.container.scrollToRange(NSRange(location: 0, length: 0))
        XCTAssertLessThan(clip.bounds.minY, cell.minY, "a jump to a place in the document is followed")
    }

    @MainActor
    private func discardLayout(of view: MarkdownTextView) throws {
        let whole = NSRange(location: 0, length: view.string.utf16.count)
        try XCTUnwrap(view.layoutManager).invalidateLayout(forCharacterRange: whole, actualCharacterRange: nil)
    }

    @MainActor
    func testTogglingSourceModeKeepsTheVisibleSectionWhenCaretIsOffscreen() async throws {
        let (host, source, location) = try await readingPositionFixture()
        let container = host.container
        let view = container.textView
        let clip = container.scrollView.contentView
        for sourceMode in [true, false] {
            container.sourceCodeMode = sourceMode
            container.ensureFullDocumentLayout()
            let lineY = try documentLineTop(at: location, in: view)
            XCTAssertEqual(lineY - clip.bounds.minY, -2, accuracy: 2)
            XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 0))
            XCTAssertEqual(view.string, source)
        }
    }

    @MainActor
    func testTogglingSourceModeDuringResizeKeepsTheVisibleSection() async throws {
        let (host, _, location) = try await readingPositionFixture()
        let container = host.container
        let view = container.textView
        let clip = container.scrollView.contentView
        let originalWidth = container.currentTextColumnWidth()
        host.window.setContentSize(NSSize(width: 410, height: 280))
        container.layoutSubtreeIfNeeded()
        XCTAssertTrue(container.isDeferringWidthTracking)

        container.sourceCodeMode = true
        container.ensureFullDocumentLayout()

        XCTAssertFalse(container.isDeferringWidthTracking)
        XCTAssertLessThan(container.currentTextColumnWidth(), originalWidth)
        XCTAssertEqual(try documentLineTop(at: location, in: view) - clip.bounds.minY, -2, accuracy: 2)
    }

    @MainActor
    func testTogglingSourceModeKeepsAnUpstreamCaretOnTheSameVisualLine() async throws {
        let (host, source, location) = try await readingPositionFixture()
        let container = host.container
        let view = container.textView
        let clip = container.scrollView.contentView
        let paragraph = (source as NSString).range(
            of: "Text whose", options: [], range: NSRange(location: location, length: source.utf16.count - location)
        )
        let manager = try XCTUnwrap(view.layoutManager)
        let firstGlyph = manager.glyphIndexForCharacter(at: paragraph.location)
        var firstLine = NSRange()
        _ = manager.lineFragmentRect(forGlyphAt: firstGlyph, effectiveRange: &firstLine)
        let boundary = manager.characterIndexForGlyph(at: NSMaxRange(firstLine))
        XCTAssertGreaterThan(boundary, paragraph.location)
        let selection = NSRange(location: boundary, length: 0)
        view.setSelectedRange(selection, affinity: .upstream, stillSelecting: false)
        XCTAssertEqual(view.selectionAffinity, .upstream)
        let original = try documentLineTop(at: boundary - 1, in: view) - clip.bounds.minY
        XCTAssertGreaterThan(original, 0)
        XCTAssertLessThan(original, clip.bounds.height)

        container.sourceCodeMode = true
        container.ensureFullDocumentLayout()

        XCTAssertEqual(try documentLineTop(at: boundary - 1, in: view) - clip.bounds.minY, original, accuracy: 2)
        XCTAssertEqual(view.selectedRange(), selection)
        XCTAssertEqual(view.string, source)
    }

    @MainActor
    func testSwitchingFromInsideTheContentsListShowsItsSourceMarker() async throws {
        let headings = (1...34).map { "## Heading \($0)\n\nA paragraph." }.joined(separator: "\n\n")
        let source = "# Contents\n\n[toc]\n\n" + headings
        let host = await modeToggleEditor(source)
        let container = host.container
        let view = container.textView
        let clip = container.scrollView.contentView
        let entries = view.tableOfContentsRowDrawItems()
        let entry = try XCTUnwrap(entries.dropFirst(17).first)
        clip.scroll(to: NSPoint(x: 0, y: entry.rect.minY + 2))
        XCTAssertEqual(clip.bounds.minY, entry.rect.minY + 2, accuracy: 1)

        container.sourceCodeMode = true
        container.ensureFullDocumentLayout()

        let marker = (source as NSString).range(of: "[toc]").location
        XCTAssertEqual(try documentLineTop(at: marker, in: view) - clip.bounds.minY, 0, accuracy: 2)
        XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 0))
        XCTAssertEqual(view.string, source)
    }

    @MainActor
    func testTogglingSourceModeKeepsTheVisibleTableRow() async throws {
        let intro = "# Introduction\n\n"
        let rows = (1...34).map { "| Entry \($0) | Value \($0) |" }.joined(separator: "\n")
        let cases = [
            ("| Name | Value |\n", "", ""), ("", "", ""),
            ("| Name | Value |\n", "> ", ""), ("", "> ", ""),
            ("| Name | Value |\n", "> ", "> A pipe | in prose\n")
        ]
        for (header, prefix, lead) in cases {
            let rawGrid = header + "| --- | --- |\n" + rows
            let grid = rawGrid.components(separatedBy: "\n").map { prefix + $0 }.joined(separator: "\n")
            let source = intro + lead + grid + "\n\nAfter the table."
            let host = await modeToggleEditor(source)
            let container = host.container
            let view = container.textView
            let clip = container.scrollView.contentView
            let row = 17 - (header.isEmpty ? 1 : 0)
            let carrier = (intro + lead + prefix).utf16.count
            if !lead.isEmpty {
                XCTAssertNil(container.sourceTextStorage.attribute(
                    .hiMarkdownRenderedTable,
                    at: intro.utf16.count,
                    effectiveRange: nil
                ))
            }
            func rowTop() throws -> CGFloat {
                let glyph = try XCTUnwrap(container.sourceTextStorage.attribute(
                    .hiMarkdownBlockImageGlyph, at: carrier, effectiveRange: nil
                ) as? MarkdownBlockImageGlyph)
                let layout = try XCTUnwrap(glyph.tableLayout)
                let frame = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier)?.rect)
                let cell = try XCTUnwrap(layout.cellRect(row: row, column: 0))
                XCTAssertNotNil(glyph.tableCells)
                return frame.minY + cell.minY * frame.width / layout.totalWidth
            }
            let top = try rowTop()
            clip.scroll(to: NSPoint(x: 0, y: top + 2))
            XCTAssertEqual(clip.bounds.minY, top + 2, accuracy: 1)
            container.sourceCodeMode = true
            container.ensureFullDocumentLayout()
            let sourceLocation = (source as NSString).range(of: "Entry 17").location
            XCTAssertEqual(try documentLineTop(at: sourceLocation, in: view) - clip.bounds.minY, -2, accuracy: 2)

            container.sourceCodeMode = false
            container.ensureFullDocumentLayout()
            XCTAssertEqual(try rowTop() - clip.bounds.minY, -2, accuracy: 2)
            XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 0))
            XCTAssertEqual(view.string, source)
        }
    }

    @MainActor
    func testSwitchingToSourceCommitsTheDraftAndKeepsTheVisibleRow() async throws {
        let intro = "# Introduction\n\n"
        let rows = (1...34).map { "| Entry \($0) | Value \($0) |" }.joined(separator: "\n")
        let source = intro + "| Name | Value |\n| --- | --- |\n" + rows + "\n\nAfter the table."
        let host = await modeToggleEditor(source)
        let container = host.container
        let view = container.textView
        let carrier = intro.utf16.count
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: carrier, displayRow: 15, displayColumn: 0))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.selectAll(nil)
        let replacement = "Revised entry with emoji 👩‍💻"
        input.insertText(replacement, replacementRange: input.selectedRange())
        let next = try XCTUnwrap(view.makeTableCellContext(carrierLocation: carrier, displayRow: 17, displayColumn: 0))
        let clip = container.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: next.cellFrame.minY + next.cellScale + 2))
        XCTAssertEqual(view.string, source, "the draft is still local before switching modes")

        container.sourceCodeMode = true
        container.ensureFullDocumentLayout()

        let expected = source.replacingOccurrences(of: "| Entry 15 |", with: "| \(replacement) |")
        XCTAssertEqual(view.string, expected)
        XCTAssertNil(view.activeTableCellField)
        let sourceLocation = (expected as NSString).range(of: "Entry 17").location
        XCTAssertEqual(try documentLineTop(at: sourceLocation, in: view) - clip.bounds.minY, -2, accuracy: 2)
    }

    /// Builds a container in a real window with a tall document so the scroll
    /// view actually scrolls, lays it out, and returns it ready for assertions.
    @MainActor
    private func scrollableEditor(_ source: String, windowHeight: CGFloat = 240) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: windowHeight),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.contentView = container
        // The system picks the scroller style from the attached pointing devices, and AppKit
        // reports the overlay style until the run loop first turns. A legacy scroller takes
        // its thickness from the clip view, which shifts every width these tests compare.
        container.scrollView.scrollerStyle = .overlay
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.applyMarkdownRendering(preservingSelection: true)
        if let tc = container.textView.textContainer {
            container.textView.layoutManager?.ensureLayout(for: tc)
        }
        container.layoutSubtreeIfNeeded()
        return container
    }

    @MainActor
    func testScrollViewEnablesCanvasMagnificationWithNaturalSizeFloor() {
        let container = scrollableEditor("# Title\n\nbody")
        let scrollView = container.scrollView
        // Pinch performs canvas magnification (inspect a region without
        // reflowing), distinct from font-size zoom; the floor is the natural 1.0
        // layout so a pinch-out never shrinks below it.
        XCTAssertEqual(
            scrollView.allowsMagnification,
            EditorPreferences.gestureZoom() && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
        XCTAssertEqual(scrollView.minMagnification, 1.0, accuracy: 0.001)
        XCTAssertGreaterThan(scrollView.maxMagnification, 1.0)

        // setMagnification clamps to the configured floor.
        scrollView.setMagnification(0.5, centeredAt: .zero)
        XCTAssertEqual(
            scrollView.magnification,
            1.0,
            accuracy: 0.001,
            "magnification cannot drop below the natural size"
        )
    }

    @MainActor
    func testScrollViewIsLayerBackedForSmoothLiveMagnification() {
        // Without a layer, NSScrollView can't composite a live pinch as a scaled
        // texture and falls back to synchronous draw(_:) at every intermediate
        // magnification tick — visible as stutter, since this text view's draw
        // pass runs the full WYSIWYG overlay pipeline. See `configureScrollView`.
        let container = scrollableEditor("# Title\n\nbody")
        XCTAssertTrue(
            container.scrollView.wantsLayer,
            "the scroll view must be layer-backed for the live pinch to use the compositor's cheap scale path"
        )
    }

    @MainActor
    func testCanvasMagnificationPinsTextContainerWidthAgainstReflow() {
        // NSScrollView's magnify machinery shrinks the clip view's *bounds* (the
        // visible logical area) as magnification increases -- indistinguishable,
        // from the perspective of the text view's `isHorizontallyResizable =
        // false` + `widthTracksTextView` configuration, from the window actually
        // getting narrower. Left unchecked, that reflows the whole document on
        // nearly every magnification tick (a scripted magnification-ramp probe
        // measured the text container's width tracking the clip view's shrinking
        // bounds on over half a 1.0-to-3.0 ramp's steps). Canvas magnification is
        // defined (see `magnify(with:)`) to scale the rendered surface WITHOUT
        // reflowing the text, so the container's wrap width must stay pinned at
        // the natural, unmagnified column width for as long as the canvas stays
        // magnified. See `syncTextContainerWidthToMagnification`.
        let container = scrollableEditor("# Title\n\n" + String(repeating: "word ", count: 200))
        let scrollView = container.scrollView
        let textView = container.textView
        guard let naturalWidth = textView.textContainer?.size.width, naturalWidth > 0 else {
            return XCTFail("text container has no width")
        }

        let center = NSPoint(x: scrollView.bounds.midX, y: scrollView.bounds.midY)
        var magnification = 1.1
        while magnification <= 3.0 {
            scrollView.setMagnification(magnification, centeredAt: center)
            container.layoutSubtreeIfNeeded()
            XCTAssertEqual(
                textView.textContainer?.size.width ?? -1,
                naturalWidth,
                accuracy: 0.5,
                "canvas magnification must not reflow the text container's wrap width (mag=\(magnification))"
            )
            magnification += 0.3
        }

        // Zooming back to the natural floor restores normal width tracking, so
        // an ordinary window/pane resize afterward still rewraps as expected.
        scrollView.setMagnification(1.0, centeredAt: center)
        container.layoutSubtreeIfNeeded()
        XCTAssertTrue(
            textView.textContainer?.widthTracksTextView ?? false,
            "returning to the natural 1.0 floor must restore automatic width tracking"
        )
    }

    @MainActor
    func testGestureZoomPreferenceGatesCanvasMagnification() {
        let defaults = UserDefaults.standard
        let key = EditorPreferences.gestureZoomKey
        let original = defaults.object(forKey: key)
        defer {
            if let original { defaults.set(original, forKey: key) } else { defaults.removeObject(forKey: key) }
        }

        defaults.set(false, forKey: key)
        XCTAssertFalse(
            scrollableEditor("# Off").scrollView.allowsMagnification,
            "with pinch zoom disabled the scroll view must not magnify"
        )

        defaults.set(true, forKey: key)
        XCTAssertEqual(
            scrollableEditor("# On").scrollView.allowsMagnification,
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
    }

    @MainActor
    func testReduceMotionSuppressesCanvasMagnificationEvenWhenGestureZoomIsOn() {
        // Canvas magnification is an interaction-triggered scale animation whose
        // live ramp and settle snap-back are NSScrollView's own (no
        // app-controlled NSAnimationContext to make instant), so honoring Reduce
        // Motion means suppressing the gesture rather than speeding an animation
        // the app never drives. The decision lives in
        // `canvasMagnificationAllowed(reduceMotion:)` so it is testable without
        // toggling the real system setting; both `configureScrollView` and
        // `magnify(with:)` route their `allowsMagnification` through it.
        let defaults = UserDefaults.standard
        let key = EditorPreferences.gestureZoomKey
        let original = defaults.object(forKey: key)
        defer {
            if let original { defaults.set(original, forKey: key) } else { defaults.removeObject(forKey: key) }
        }

        defaults.set(true, forKey: key)
        XCTAssertFalse(
            MarkdownTextView.canvasMagnificationAllowed(reduceMotion: true),
            "Reduce Motion must suppress canvas magnification even with the gesture-zoom preference on"
        )
        XCTAssertTrue(
            MarkdownTextView.canvasMagnificationAllowed(reduceMotion: false),
            "with Reduce Motion off and the preference on, canvas magnification is allowed"
        )

        defaults.set(false, forKey: key)
        XCTAssertFalse(
            MarkdownTextView.canvasMagnificationAllowed(reduceMotion: false),
            "the gesture-zoom preference still gates magnification independent of Reduce Motion"
        )
    }

    @MainActor
    func testCanvasMagnificationSurvivesTheSettleReRender() {
        // A pinch ends by re-rasterizing bitmap blocks (tables) at the settled
        // magnification (`canvasMagnificationDidSettle`), which mutates
        // `renderSettings` and re-applies the whole rendering. That re-render must
        // NOT reset the scroll view's magnification — otherwise a pinch-zoom snaps
        // back to 1.0 the instant the fingers lift.
        let container = scrollableEditor("# Title\n\n| A | B |\n|---|---|\n| 1 | 2 |\n")
        let scrollView = container.scrollView

        scrollView.setMagnification(2.0, centeredAt: .zero)
        XCTAssertEqual(scrollView.magnification, 2.0, accuracy: 0.001, "precondition: zoomed in")

        container.canvasMagnificationDidSettle(scrollView.magnification)

        XCTAssertEqual(
            scrollView.magnification,
            2.0,
            accuracy: 0.001,
            "the settle re-render must preserve the canvas magnification, not snap back to 1.0"
        )
    }

    @MainActor
    func testTogglingACheckboxWhileCanvasMagnifiedDoesNotCollapseOrGrowUnbounded() {
        // User-reported (#7/#8): after a trackpad pinch-zoom, toggling a
        // checkbox collapsed the document to raw source, and an edit could
        // make the right side grow unbounded. `isCanvasMagnified` forces the
        // full (non-incremental, non-windowed) parse+apply path for exactly
        // this reason (see its doc comment) — this pins that mitigation
        // against the actual reported repro: magnify, then toggle a checkbox.
        let source = "# Title\n\nSome body text.\n\n- [ ] A task to toggle"
        let container = scrollableEditor(source)
        let scrollView = container.scrollView
        let textView = container.textView
        guard let naturalWidth = textView.textContainer?.size.width, naturalWidth > 0 else {
            return XCTFail("text container has no width")
        }

        scrollView.setMagnification(2.0, centeredAt: .zero)
        container.syncTextContainerWidthToMagnification()
        XCTAssertTrue(container.isCanvasMagnified, "precondition: canvas is magnified")

        let checkbox = (source as NSString).range(of: "[ ]")
        XCTAssertTrue(container.toggleTaskListCompletion(at: checkbox.location))
        container.layoutSubtreeIfNeeded()

        // Not "collapsed to raw source": the un-toggled heading/list markup
        // stays concealed (rendered), not exposed as literal `#`/`-` text —
        // Source Code Mode is the only path that should ever show raw syntax.
        XCTAssertFalse(container.sourceCodeMode, "toggling a checkbox must not flip the document into source mode")
        let rendered = textView.attributedString()
        var sawConcealedHeadingMarkup = false
        rendered.enumerateAttribute(.foregroundColor, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, range, _ in
            if range.length > 0, (value as? NSColor) == .clear { sawConcealedHeadingMarkup = true }
        }
        XCTAssertTrue(
            sawConcealedHeadingMarkup,
            "heading/list markup must still be concealed, not reverted to raw source"
        )

        // Not "runaway container width": still pinned to the natural column
        // width while the canvas stays magnified, not tracking the magnified
        // clip view's bounds (which would grow or shrink it away from natural).
        XCTAssertEqual(
            textView.textContainer?.size.width ?? -1,
            naturalWidth,
            accuracy: 0.5,
            "an edit while magnified must not let the text container width drift from natural"
        )
        XCTAssertTrue(textView.string.contains("[x]"), "the checkbox still toggled")
    }

    @MainActor
    func testTogglingABottomCheckboxKeepsTheScrollPosition() {
        let body = (1...60).map { "Line \($0)." }.joined(separator: "\n\n")
        let source = "# Top\n\n\(body)\n\n- [ ] A task near the bottom"
        let container = scrollableEditor(source)
        let textView = container.textView
        let scrollView = container.scrollView

        // Scroll to the bottom, where the task lives.
        let maxY = max(0, textView.bounds.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: maxY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let originBefore = scrollView.contentView.bounds.origin

        let checkbox = (source as NSString).range(of: "[ ]")
        XCTAssertTrue(container.toggleTaskListCompletion(at: checkbox.location))

        let originAfter = scrollView.contentView.bounds.origin
        XCTAssertEqual(
            originAfter.y,
            originBefore.y,
            accuracy: 1.0,
            "toggling a checkbox must not scroll the editor away from where the user was looking"
        )
        XCTAssertTrue(textView.string.contains("[x]"), "the checkbox still toggled")
    }
}
