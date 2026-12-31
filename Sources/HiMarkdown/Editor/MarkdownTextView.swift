import AppKit

final class MarkdownTextView: NSTextView, @preconcurrency NSTextFinderClient {
    weak var markdownContainer: MarkdownTextViewContainer?

    /// A displayed table, attachment or hidden marker may still describe the
    /// previous keystroke while the next render is pending.
    var hasCurrentRenderedSource: Bool {
        guard textStorage?.editedMask.contains(.editedCharacters) != true else { return false }
        guard let container = markdownContainer else { return true }
        return container.lastRenderedTextVersion == container.textVersion
    }

    /// Floating contextual toolbar shown above the table the caret is in (see
    /// MarkdownTextView+TableToolbar). Lazily created on first table entry.
    var tableToolbar: MarkdownTableToolbar?
    var pendingTableCellOpen: ((MarkdownTextView) -> Void)?
    var isOpeningTableCell = false
    /// The position of the page when a range was last revealed while a table cell was being edited.
    var pageBeforeReveal: NSPoint?
    /// The transient popover for choosing a fenced block's language. Held so it
    /// stays alive while shown and can be dismissed on selection (see
    /// MarkdownTextView+CodeLanguagePicker).
    var codeLanguagePickerPopover: NSPopover?
    var linkEditorPopover: NSPopover?
    lazy var wikilinkNames = WikilinkNameList(editor: self)
    var placeholderText: String? { didSet { needsDisplay = true } }
    /// The space to the left of the text column. Nil centers the column.
    var leadingMargin: CGFloat? {
        didSet {
            invalidateTextContainerOrigin()
            needsDisplay = true
        }
    }

    override var textContainerOrigin: NSPoint {
        var origin = super.textContainerOrigin
        if let leadingMargin { origin.x = leadingMargin }
        return origin
    }

    /// True while an arrow-key override walks the caret across concealed runs
    /// (`moveCaret(forward:by:)`): the selection
    /// normalizer must not snap the intermediate positions back, or the walk
    /// converges on its own start and the key press becomes a no-op.
    var isAdjustingCaretAcrossConcealedRuns = false
    /// How many caret rules are moving the caret inside one another.
    var caretSettlingDepth = 0
    var renderedBlockSelectionGesture: RenderedBlockSelectionGesture?
    var inlineEntry: InlineEntry?
    var formattedComposition: MarkdownFormattedComposition?
    /// The text without what an input method is composing. The document has this
    /// text until the composition is confirmed.
    var sourceBeforeComposition: String?
    /// Selection AppKit temporarily clears when it starts Replace All.
    var findCaretBeforeSelectionReset: (location: Int, version: Int, sessionID: UUID?)?
    /// True for the duration of `paste(_:)`. A lone "\n" reaching the change
    /// delegate is normally treated as Return (IME commits insert it that
    /// way), but a PASTED newline must insert literally — see the coordinator.
    var isPerformingPaste = false
    /// True while the text system moves text inside the document. It has computed where to delete
    /// and insert, so no edit may take the place of its own.
    var isPerformingDrop = false
    /// True only for the duration of a `draw(_:)` pass. While set, the overlay
    /// drawers share one cached `visibleCharacterRange` instead of each querying
    /// TextKit. See `visibleCharacterRange(for:)`.
    var drawPassActive = false
    var drawPassVisibleRanges: [(rect: NSRect, range: NSRange?)] = []
    var drawPassCodeBlockPanels: [(rect: NSRect, panels: [MarkdownPageDecorations.CodePanel])] = []
    var tableOfContentsTrackingArea: NSTrackingArea?
    var tableOfContentsPointerInWindow: NSPoint?
    var tableOfContentsPointerTarget: ContentsPointerTarget?
    var tableOfContentsHoverRefreshPending = false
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
        if sourceBeforeComposition != nil, !hasMarkedText() { sourceBeforeComposition = nil }
        invalidateSourceLineNumbers()
    }

    override func unmarkText() {
        defer { sourceBeforeComposition = nil }
        if formattedComposition != nil, hasMarkedText() {
            let marked = markedRange()
            let candidate = (string as NSString).substring(with: marked)
            if commitFormattedComposition(with: candidate, replacing: marked) { return }
        }
        let wasComposing = hasMarkedText()
        super.unmarkText()
        if wasComposing { markdownContainer?.scheduleTypewriterRecenter() }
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
        defer {
            drawPassActive = false; drawPassVisibleRanges.removeAll(keepingCapacity: true); drawPassCodeBlockPanels
                .removeAll(keepingCapacity: true)
        }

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
        // Block-list-driven overlays (callout panels, blockquote bars,
        // thematic-break rules) read from the cached `lastRenderedDocument`
        // instead of `NSTextStorage` attribute markers, so they remain
        // visible across the in-flight window between an immediate keystroke
        // `edited(.editedCharacters)` and the debounced render commit.
        drawQuotesAndCallouts(in: dirtyRect)
        drawCodeBlockPanels(in: dirtyRect)
        drawCodeBlockLineNumbers(in: dirtyRect)
        drawSourceCodeModeLineNumbers(in: dirtyRect)
        drawTextFills(in: dirtyRect)
        super.draw(dirtyRect)
        drawGeneratedBlockSelection(in: dirtyRect)
        drawBlockListThematicBreaks(in: dirtyRect)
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
        guard !isOverRenderedTableOfContents(at: point) else { return nil }
        if let cell = tableCellEditContext(at: point, refreshingStaleGrid: true) {
            return tableContextMenu(for: cell)
        }
        let charIndex = characterIndexForInsertion(at: point)
        selectWordForContextMenuIfNeeded(at: charIndex)

        let menu = super.menu(for: event) ?? NSMenu()
        appendWritingContextMenuItems(to: menu)
        appendImageContextMenuItems(to: menu, atCharacterIndex: charIndex)

        guard frozenTableBlock(containing: charIndex) == nil,
              markdownContainer?.isTableContextAvailable(at: charIndex) == true else {
            return menu
        }

        // A right-click does not move the caret. Move the active selection to the
        // clicked table cell so contextual table commands target that location.
        setSelectedRange(NSRange(location: charIndex, length: 0))

        appendTableMenuItems(to: menu)
        return menu
    }
}
