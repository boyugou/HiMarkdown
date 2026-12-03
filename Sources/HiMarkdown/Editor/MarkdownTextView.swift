import AppKit

final class MarkdownTextView: NSTextView {
    weak var markdownContainer: MarkdownTextViewContainer?
    /// Floating contextual toolbar shown above the table the caret is in (see
    /// MarkdownTextView+TableToolbar). Lazily created on first table entry.
    var tableToolbar: MarkdownTableToolbar?
    var pendingTableCellOpen: DispatchWorkItem?
    /// The transient popover for choosing a fenced block's language. Held so it
    /// stays alive while shown and can be dismissed on selection (see
    /// MarkdownTextView+CodeLanguagePicker).
    var codeLanguagePickerPopover: NSPopover?
    var placeholderText: String? { didSet { needsDisplay = true } }

    /// True while an arrow-key override walks the caret across concealed runs
    /// (`moveLeft`/`stepBeforeFrozenBlockMarkupIfNeeded`): the selection
    /// normalizer must not snap the intermediate positions back, or the walk
    /// converges on its own start and the key press becomes a no-op.
    var isAdjustingCaretAcrossConcealedRuns = false
    /// True for the duration of `paste(_:)`. A lone "\n" reaching the change
    /// delegate is normally treated as Return (IME commits insert it that
    /// way), but a PASTED newline must insert literally — see the coordinator.
    var isPerformingPaste = false
    /// True only for the duration of a `draw(_:)` pass. While set, the overlay
    /// drawers share one cached `visibleCharacterRange` instead of each querying
    /// TextKit. See `visibleCharacterRange(for:)`.
    var drawPassActive = false
    var drawPassVisibleRanges: [(rect: NSRect, range: NSRange?)] = []
    var drawPassCodeBlockPanels: [(rect: NSRect, panels: [(rect: NSRect, style: MarkdownCodeBlockBackground)])] = []
    var cursorAffordanceCache: (
        point: NSPoint,
        visibleRect: NSRect,
        textVersion: Int,
        selectionRanges: [NSRange],
        isDeferringWidthTracking: Bool,
        result: Bool
    )?

    override var string: String {
        didSet { needsDisplay = true }
    }

    override func didChangeText() {
        super.didChangeText()
        if let container = markdownContainer, container.sourceCodeMode {
            let width = container.renderer.sourceLineNumberGutterWidth(lineCount: container.sourceTextStorage.sourceLineStarts.count)
            let viewport = visibleRect
            setNeedsDisplay(NSRect(x: textContainerOrigin.x, y: viewport.minY, width: width, height: viewport.height), avoidAdditionalLayout: true)
        }
    }

    override func unmarkText() {
        super.unmarkText()
        markdownContainer?.scheduleMarkdownRendering(preservingSelection: true)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Repaint baked attachment images (mermaid, table grids) for the new
        // light/dark appearance; plain text adapts via dynamic colors on its own.
        markdownContainer?.refreshRenderingForAppearanceChange()
    }

    override func draw(_ dirtyRect: NSRect) {
        // Every overlay drawer below resolves the same visible character range
        // from this one dirtyRect; share a single computation across the pass.
        drawPassActive = true
        drawPassVisibleRanges.removeAll(keepingCapacity: true)
        drawPassCodeBlockPanels.removeAll(keepingCapacity: true)
        defer { drawPassActive = false; drawPassVisibleRanges.removeAll(keepingCapacity: true); drawPassCodeBlockPanels.removeAll(keepingCapacity: true) }

        // Attach the spell-check layout delegate lazily, here at draw time, where
        // accessing `layoutManager` already forces TextKit 1 compatibility. Doing
        // it at configuration time would force that mode earlier than normal use
        // and change headless (never-drawn) edit behavior.
        if let container = markdownContainer, layoutManager?.delegate == nil {
            layoutManager?.delegate = container.spellCheckLayoutDelegate
        }

        // The text view disables AppKit's built-in background so SwiftUI can
        // theme the editor canvas. Manual overlays (math previews, rendered
        // block images, glyph replacements) still need a concrete clear pass:
        // when a partial render removes one, transparent drawing can otherwise
        // leave the previous pixels in the backing store until a larger redraw.
        drawEditorCanvasBackground(in: dirtyRect)

        // During window/split-view resize bursts the text container width is
        // intentionally frozen. Keep those intermediate frames cheap: AppKit's
        // own text draw can reuse the frozen layout, while our decorative
        // overlays would force fresh glyph-range and panel-geometry queries for
        // every animation frame. Finalization redraws the overlays once at the
        // settled width.
        if markdownContainer?.isDeferringWidthTracking == true {
            super.draw(dirtyRect)
            drawPlaceholderIfNeeded()
            return
        }

        // Panels drawn here sit behind the glyphs that super.draw renders.
        //
        // Block-list-driven overlays (alert backgrounds, blockquote bars,
        // thematic-break rules) read from the cached `lastRenderedDocument`
        // instead of `NSTextStorage` attribute markers, so they remain
        // visible across the in-flight window between an immediate keystroke
        // `edited(.editedCharacters)` and the debounced render commit.
        drawBlockListAlertBackgrounds(in: dirtyRect)
        drawBlockListBlockquoteBars(in: dirtyRect)
        drawBlockListNestedAlertBackgrounds(in: dirtyRect)
        drawCodeBlockPanels(in: dirtyRect)
        drawCodeBlockLineNumbers(in: dirtyRect)
        drawSourceCodeModeLineNumbers(in: dirtyRect)
        drawBlockListThematicBreaks(in: dirtyRect)
        drawBlockListHeadingDividers(in: dirtyRect)
        drawInlineCodeBackgrounds(in: dirtyRect)
        super.draw(dirtyRect)
        drawImagePreviews(in: dirtyRect)
        // Rendered glyphs over concealed source markup, painted after super.draw
        // so they sit above the (concealed, clear) literal text. NSTextAttachment
        // can't be used — TextKit 2 strips attachments off non-U+FFFC chars.
        drawBlockImageGlyphs(in: dirtyRect)
        drawBlockImageSelectionTint(in: dirtyRect)
        drawInlineImageGlyphs(in: dirtyRect)
        drawBulletGlyphs(in: dirtyRect)
        drawCheckboxGlyphs(in: dirtyRect)
        drawMathFenceGlyphs(in: dirtyRect)
        drawMathPreviews(in: dirtyRect)
        drawTableOfContents(in: dirtyRect)
        drawPlaceholderIfNeeded()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let charIndex = characterIndexForInsertion(at: point)
        selectWordForContextMenuIfNeeded(at: charIndex)

        let menu = super.menu(for: event) ?? NSMenu()
        appendWritingContextMenuItems(to: menu)
        appendImageContextMenuItems(to: menu, atCharacterIndex: charIndex)

        guard markdownContainer?.isTableContextAvailable(at: charIndex) == true else {
            return menu
        }

        // A right-click does not move the caret. Move the active selection to the
        // clicked table cell so contextual table commands target that location.
        setSelectedRange(NSRange(location: charIndex, length: 0))

        appendTableMenuItems(to: menu)
        return menu
    }

    override func mouseDown(with event: NSEvent) {
        cancelPendingTableCellOpen()
        // Most branches below handle the click themselves and never reach `super`,
        // which is where AppKit lets the input method commit its composition.
        markdownContainer?.commitInputMethodComposition()

        let point = convert(event.locationInWindow, from: nil)
        let unmodified = event.modifierFlags.intersection([.shift, .option, .control, .command]).isEmpty
        if unmodified, handleTableCellClick(at: point, clickCount: event.clickCount) { return }
        if activeTableCellField != nil {
            dismissTableCellEditor(commit: true)
            window?.makeFirstResponder(self)
        }
        let characterLocation = characterIndexForInsertion(at: point)

        if event.modifierFlags.contains(.command),
           markdownContainer?.openLink(at: characterLocation) == true {
            return
        }

        // Toggle a task checkbox only on a plain primary single click. With no
        // guard, a Shift-click (extend selection), an Option/Control-click, or
        // the second mouse-down of a double-click would flip the checkbox and
        // swallow the event instead of doing the modifier's normal job.
        let isPlainPrimaryClick = event.clickCount == 1 && unmodified
        if isPlainPrimaryClick,
           markdownContainer?.toggleTaskListCompletion(at: characterLocation) == true {
            return
        }

        // A click on a rendered `[toc]` row scrolls to that heading. Route
        // through the container's clamping navigation: the heading offset is
        // baked into the rendered glyph and can outlive an edit that shrank the
        // document (rendering is debounced), so an unclamped setSelectedRange
        // would throw NSRangeException.
        if isPlainPrimaryClick, let headingLocation = tableOfContentsHeadingLocation(forClickAt: point) {
            markdownContainer?.scrollToRange(NSRange(location: headingLocation, length: 0))
            return
        }

        if isPlainPrimaryClick, let target = generatedBlockCaretRedirect(at: characterLocation) {
            window?.makeFirstResponder(self)
            setSelectedRange(NSRange(location: target, length: 0))
            return
        }

        // Double-clicking a rendered image opens it in a full-window lightbox.
        // A single click still falls through to place the caret for editing.
        if event.clickCount == 2, let preview = imagePreview(at: point) {
            MarkdownImageZoomOverlay.present(image: preview.image, altText: preview.altText, over: self)
            return
        }

        // Same plain-click rule as the checkbox toggle above: a modified click
        // keeps its normal meaning (extend selection, etc.) instead of opening
        // a cell editor or seeding a caret at a glyph carrier.
        if isPlainPrimaryClick,
           handleCodeLanguageLabelClick(at: point)
               || handleBlockImageGlyphClick(at: point) {
            return
        }

        if !event.modifierFlags.contains(.shift), let redirectedLocation = paragraphSeparatorCaretLocation(forCharacterIndex: characterLocation) {
            setSelectedRange(NSRange(location: redirectedLocation, length: 0))
            return
        }

        // A plain click on a code block's concealed ``` fence is steered onto the
        // editable code, not the fence (see `codeFenceContentRedirect`).
        if !event.modifierFlags.contains(.shift),
           let codeContent = codeFenceContentRedirect(forCharacterIndex: characterLocation) {
            setSelectedRange(NSRange(location: codeContent, length: 0))
            return
        }

        super.mouseDown(with: event)
    }

}
