import EditorKit
import MarkdownCore
import MarkdownExport
import MarkdownRender
import UIKit

/// Drives the iOS WYSIWYG editor: owns the renderer, applies styled output to
/// the text view on every text/selection change, and routes structural typing
/// (Return, paired delimiters, smart punctuation) through the shared EditorKit
/// edit-plan computers — the same pure logic the macOS editor uses.
///
/// Local edits and selection changes regenerate styles for the affected paragraphs
/// and constructs. Structural and presentation changes can require a full render.
@MainActor
final class MarkdownEditorController: NSObject, UITextViewDelegate {
    let textView: MarkdownTextView

    private(set) var renderer: MarkdownAttributeRenderer
    let localPictures = LocalPictureLoader()
    private(set) lazy var typingHelp = MarkdownTypingHelpCoordinator(textView: textView) { [weak self] in
        self?.typingHelpAtCaret ?? .none
    }

    private(set) var renderSettings: EditorRenderSettings
    private(set) var syntaxOptions: MarkdownSyntaxOptions

    /// Guards against the re-render feedback loop: applying styled output mutates
    /// the text view (and its selection), which would otherwise re-enter the
    /// delegate callbacks and recurse.
    private var isApplyingRendering = false
    private var isReplacingSource = false
    private var isApplyingSourceEdit = false
    private var pendingEmphasisPair: MarkdownPairedDelimiterTyping.EmphasisPair?
    private var hasEditingFocus = false
    /// Formatting chosen with nothing to enclose yet, and the text it was chosen in.
    var pendingInlineFormat: (format: MarkdownPendingInlineFormat, revision: UInt64, sourceLength: Int)?

    var parseCache: MarkdownEditorParseCache { textView.parseCache }
    /// Inputs that decide whether the last applied presentation can be reused.
    private var lastRender: (revision: UInt64, width: CGFloat, dark: Bool, imageBaseURL: URL?, revealsSelection: Bool)?
    var hasCurrentRenderedSource: Bool {
        lastRender?.revision == parseCache.characterRevision && !textView.textStorage.editedMask
            .contains(.editedCharacters)
    }

    /// The bar above the keyboard and the panel of text styles.
    private(set) lazy var editingControls = EditingControls(controller: self)

    func parsedDocument(for source: String) -> ParsedMarkdown {
        parseCache.resolve(source).document
    }

    /// Coalesces rapid edits and selection changes into a render after input settles.
    private var pendingRender: DispatchWorkItem?
    /// The in-place table cell editor currently presented, if any.
    var activeCellField: TableCellField?
    var restoredTableCell: (selection: EditUndoDestination, revision: UInt64)?
    var tableUndoEpoch: UInt64 = 0
    /// Backing for the link-resolution document URL (see +Links).
    var linkDocumentURL: URL?

    /// Renderer access for table-cell layout reconstruction.
    func styledTableCell(_ source: String, isHeader: Bool) -> NSAttributedString {
        renderer.styledTableCell(source, isHeader: isHeader, renderMath: true)
    }

    func refreshTableCellDraft(_ field: TableCellField) {
        field.setDraftRenderer(renderer)
    }

    func tableCellEditorStyle(for context: TableCellContext) -> (font: UIFont, text: UIColor, background: UIColor) {
        (
            renderer.bodyFont(
                ofSize: CGFloat(renderSettings.bodyFontSize),
                weight: context.isHeader ? .semibold : .regular
            ),
            renderSettings.palette.color(.text),
            tableCellEditorBackground(for: context)
        )
    }

    private func tableCellEditorBackground(for context: TableCellContext) -> UIColor {
        let shade = renderSettings.palette.color(.codeBackground)
        if context.isHeader { return shade }
        let base = renderSettings.palette.color(.background)
        let dataIndex = context.displayRow - (context.isHeaderless ? 0 : 1)
        guard dataIndex % 2 == 1 else { return base }
        // The raster's translucent zebra shade is composited over the canvas;
        // the editor needs the same opaque color to conceal the reading text.
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var sr: CGFloat = 0, sg: CGFloat = 0, sb: CGFloat = 0, sa: CGFloat = 0
        guard base.getRed(&r, green: &g, blue: &b, alpha: &a),
              shade.getRed(&sr, green: &sg, blue: &sb, alpha: &sa) else { return base }
        return UIColor(red: r * 0.55 + sr * 0.45, green: g * 0.55 + sg * 0.45, blue: b * 0.55 + sb * 0.45, alpha: 1)
    }

    private func scheduleRender(delay: TimeInterval = 0.08) {
        pendingRender?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isApplyingRendering, self.textView.markedTextRange == nil else { return }
            self.applyRendering(preservingSelection: true)
        }
        pendingRender = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Called after every committed source change so a host (document model,
    /// autosave) can persist the new Markdown. The argument is the verbatim
    /// source — equal to what would be written to disk.
    var onSourceChange: ((String) -> Void)?

    /// Refreshes visible outline rows when the document, caret or reading position changes.
    var onOutlineChange: (() -> Void)?

    /// Asks the host (the editor view controller) to present an image picker; the
    /// controller itself is not a view controller, so it can't present.
    var onRequestImageInsertion: (() -> Void)?
    var onPasteImage: ((MarkdownPastedImage) -> Void)?

    /// Asks the host to create a new document (the ⌘N shortcut, reachable while
    /// the editor holds focus). The create/open flow lives on the file browser,
    /// which the controller can't reach — the host routes to it.
    var onRequestNewDocument: (() -> Void)?

    /// Asks the host to present the export options (the ⌘⇧E shortcut). Export
    /// renders and shares a file, which needs a view controller to present the
    /// share sheet — the controller forwards to the host.
    var onRequestExport: (() -> Void)?

    /// Asks the host to edit the address of the link under the caret, or for the
    /// text and the address of a new link.
    var onRequestLinkEdit: ((MarkdownExistingLink) -> Void)?
    var onRequestNewLink: ((MarkdownNewLink) -> Void)?
    /// Asks the host whether a link leads to a note it can open, and opens it.
    var canOpenLinkedDocument: ((URL) -> Bool)?
    var onOpenLinkedDocument: ((URL, String?) -> Void)?

    /// Inserts a Markdown image reference at the caret. The host supplies a
    /// relative file name or a self-contained image URL. Writing continues
    /// after the image: its markup is hidden, so a caret left between the
    /// brackets would split the reference on Return.
    func insertImageReference(destination: String) {
        commitActiveCellEditor()
        let range = textView.selectedRange
        let markdown = "![](\(destination))"
        apply(
            replacementRange: range,
            replacementString: markdown,
            selectedAfter: NSRange(location: range.location + markdown.utf16.count, length: 0)
        )
    }

    private enum OutlineAnchor {
        case selection, viewport, destination(Int)
    }

    private var outlineAnchor = OutlineAnchor.selection

    /// The last deliberate navigation decides which section is active. Reading
    /// a different section leaves the user's insertion point and selection intact.
    var outlineLocation: Int {
        switch outlineAnchor {
        case .selection: return textView.selectedRange.location
        case .destination(let location): return location
        case .viewport:
            let point = CGPoint(
                x: textView.textContainerInset.left,
                y: textView.bounds.minY + textView.adjustedContentInset.top + textView
                    .textContainerInset.top
            )
            guard let position = textView.closestPosition(to: point) else { return textView.selectedRange.location }
            return textView.offset(from: textView.beginningOfDocument, to: position)
        }
    }

    /// Reading another section keeps the insertion point where it was. Close
    /// the keyboard so the next keystroke cannot reach that offscreen caret.
    func scrollToSourceLocation(_ location: Int) {
        textView.clearSearchIndicator()
        if textView.isFirstResponder { textView.resignFirstResponder() }
        let length = textView.textStorage.length
        guard length > 0 else { return }
        let target = min(max(0, location), length)
        let character = min(target, length - 1)
        let manager = textView.layoutManager
        // A fragment beyond the first layout gap has an estimated vertical
        // position. UIKit can snap back to the old viewport when it fills the
        // gap. Resolve that jump in document order, then resume lazy layout.
        let crossesGap = manager.allowsNonContiguousLayout && character >= manager.firstUnlaidCharacterIndex()
        if crossesGap { manager.allowsNonContiguousLayout = false }
        defer { if crossesGap { manager.allowsNonContiguousLayout = true } }
        manager.ensureLayout(forCharacterRange: NSRange(location: character, length: 1))
        let glyph = manager.glyphIndexForCharacter(at: character)
        let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        textView.layoutIfNeeded()
        let inset = textView.adjustedContentInset
        let top = -inset.top
        let bottom = max(top, textView.contentSize.height - textView.bounds.height + inset.bottom)
        let offset = target == length ? bottom : line.minY - inset.top
        outlineAnchor = .destination(target)
        textView.setContentOffset(
            CGPoint(x: textView.contentOffset.x, y: min(bottom, max(top, offset))),
            animated: false
        )
        onOutlineChange?()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        outlineAnchor = .viewport
    }

    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        outlineAnchor = .viewport
        return true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard case .viewport = outlineAnchor, !isApplyingRendering, !isReplacingSource,
              textView.markedTextRange == nil else { return }
        onOutlineChange?()
    }

    /// Whether typed straight quotes / hyphens convert to curly quotes and
    /// dashes as you type. Off by default, matching the Mac editor.
    var smartPunctuationEnabled = EditorPreferenceStore.smartPunctuation
    /// Whether smart punctuation prefers em dashes when converting typed hyphens.
    var preferEmDashes = EditorPreferenceStore.preferEmDashes

    init(
        renderSettings: EditorRenderSettings = .default,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) {
        self.renderSettings = renderSettings
        self.syntaxOptions = syntaxOptions
        self.renderer = MarkdownAttributeRenderer(
            settings: renderSettings,
            syntaxOptions: syntaxOptions,
            remoteImageProvider: renderSettings.loadsRemoteImages
                ? { MarkdownRemoteImageLoader.shared.image(for: $0) }
                : nil
        )
        self.textView = MarkdownTextView(syntaxOptions: syntaxOptions)
        super.init()
        connectPictureLoader()
        localPictures.onArrival = { [weak self] in self?.asyncRenderedImageDidBecomeAvailable() }
        textView.backgroundColor = renderSettings.palette.color(.background)
        textView.delegate = self
        editingControls.refresh()
        configureInputActions()
        // Re-render when an offscreen Mermaid render lands, so the
        // image is painted in place of its placeholder. Notification-based:
        // a single-callback slot meant a second scene's controller stole the
        // hook and the first scene's placeholders never refreshed.
        NotificationCenter.default.addObserver(
            self, selector: #selector(renderedImageBecameAvailable),
            name: Self.renderedImageAvailableNotification, object: nil
        )
        MermaidImageRenderer.shared.onImageAvailable = {
            NotificationCenter.default.post(
                name: MarkdownEditorController.renderedImageAvailableNotification,
                object: nil
            )
        }
        MarkdownRemoteImageLoader.shared.addImageObserver(self)
        // Foregrounding retries diagrams that failed transiently (a cold-
        // start timeout was remembered for the app's lifetime) and re-renders
        // in case the appearance changed while backgrounded.
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification, object: nil
        )
    }

    // MARK: - Source

    var source: String {
        get { textView.textStorage.string }
        set { replaceSource(newValue) }
    }

    func replaceSource(_ newValue: String, prepared: MarkdownOpeningParse? = nil) {
        guard !newValue.isLiterallyEqual(to: textView.textStorage.string) else { return }
        pendingEmphasisPair = nil
        pendingInlineFormat = nil
        tableUndoEpoch &+= 1
        restoredTableCell = nil
        textView.clearSearchIndicator()
        isReplacingSource = true
        outlineAnchor = .selection
        defer {
            isReplacingSource = false
            onOutlineChange?()
        }
        // A remote reload can land mid-interaction: an open cell editor
        // holds a context into the OLD document (committing it would land at
        // wrong offsets or overwrite the incoming content), and replacing
        // storage under an IME composition destroys the marked text. Discard
        // the cell edit (do NOT commit it) and end composition first.
        cancelActiveCellEditor()
        if textView.markedTextRange != nil { textView.unmarkText() }
        lastRender = nil
        // With no prior characters or selection to preserve, the initial
        // storage transaction can install the fully styled document at once.
        if textView.textStorage.length == 0, canRender, textView.textStorage.editedMask.isEmpty {
            render(initialDocument: parseCache.parseForOpening(newValue, prepared: prepared))
            return
        }
        textView.textStorage.setAttributedString(NSAttributedString(string: newValue))
        applyRendering(preservingSelection: false)
    }

    /// Finish native input while the document is still accepting changes.
    func commitPendingInput() {
        commitActiveCellEditor()
        if textView.markedTextRange != nil { textView.unmarkText() }
    }

    // MARK: - Rendering

    private var renderWidth: CGFloat {
        textView.contentWidth
    }

    private var canRender: Bool {
        !isApplyingRendering && textView.markedTextRange == nil && activeCellField == nil
    }

    /// Re-renders the current source into styled output and applies it to the
    /// text view, revealing the markup intersecting the caret/selection.
    func applyRendering(preservingSelection: Bool) {
        guard canRender else { return }
        // Ranges arrive when the native character transaction closes. Painting
        // inside it would mix pre-edit offsets with an already-mutated string.
        guard !textView.textStorage.editedMask.contains(.editedCharacters) else {
            scheduleRender()
            return
        }

        render()
    }

    private func render(initialDocument: MarkdownParseState? = nil) {
        isApplyingRendering = true
        defer { isApplyingRendering = false }

        let selectedRange = textView.selectedRange
        // UIKit keeps a selection when the keyboard closes. Retain it for the
        // next edit while presenting the document without an editing caret.
        let revealsSelection = hasEditingFocus || selectedRange.length > 0
        let parsed = initialDocument ?? parseCache.current()
        let document = parsed.document
        let source = document.source
        let dark = textView.traitCollection.userInterfaceStyle == .dark
        let width = renderWidth

        // Identical inputs → identical output; skip entirely (redundant
        // debounce firings, repeated selection notifications).
        let revision = parseCache.characterRevision
        let imageBaseURL = linkDocumentURL?.deletingLastPathComponent()
        let samePresentation = lastRender?.width == width && lastRender?.dark == dark && lastRender?
            .imageBaseURL == imageBaseURL
        if samePresentation, lastRender?.revision == revision, lastRender?.revealsSelection == revealsSelection,
           parseCache.paintedSelection == selectedRange {
            return
        }

        // Resolve the document's image root (front-matter `root-url`) per render
        // so `/`-rooted image paths preview against it — it tracks the live text,
        // so it can't live on the long-lived renderer. Mirrors the macOS render.
        let previousImageRoot = renderer.imageRootURL
        renderer.imageRootURL = MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: imageBaseURL)
        // The iOS overlay does not paint the macOS "preview below the source"
        // for an active `$$…$$` block, so suppress its gap reservation and `$$`
        // concealment: the active block stays clean editable source with no dead
        // band, and the rendered image returns when the caret leaves.
        renderer.drawsActiveMathBlockPreview = false
        // The render rasterizes the table grid offscreen via UIGraphicsImageRenderer.
        // Its cell text and fill colors are dynamic palette colors (`.label` /
        // `.codeSurface` for the default theme) that resolve against
        // `UITraitCollection.current`. During an appearance-change callback that
        // ambient trait is stale, so an unpinned raster bakes the wrong side
        // (a light-mode table rendered with dark colors, or vice versa, leaving a
        // non-zebra body row unreadable). Pin the whole render to the text view's
        // authoritative trait so every dynamic color resolves to the live
        // appearance.
        let mathDefinitionsChanged = renderer.updateMathDefinitions(for: document)
        let windows = samePresentation && !mathDefinitionsChanged && renderer.imageRootURL == previousImageRoot
            ? parseCache.renderWindows(selection: selectedRange)
            : nil
        let index = initialDocument.map { MarkdownEditorRenderIndex($0, previous: nil, window: nil) } ?? parseCache
            .renderIndex
        let full = NSRange(location: 0, length: index?.source.length ?? textView.textStorage.length)
        textView.traitCollection.performAsCurrent {
            for window in windows ?? [full] where window.length > 0 {
                let attributed = renderer.render(
                    document: document, width: width, activeRanges: revealsSelection ? [selectedRange] : [],
                    imageBaseURL: imageBaseURL,
                    nestedEmphasisSpans: parsed.nestedEmphasis, nestedLinkSpans: parsed.nestedLinks,
                    sourceOrderedNestedEmphasisSpans: parsed.sourceOrderedNestedEmphasis,
                    sourceOrderedNestedLinkSpans: parsed.sourceOrderedNestedLinks,
                    linkedImageSpans: parsed.linkedImages,
                    sourceOrderedLinkedImageSpans: parsed.sourceOrderedLinkedImages,
                    restrictedTo: window == full ? nil : window,
                    sourceOrderedBlocks: parsed.sourceOrderedBlocks, sourceOrderedSpans: parsed.sourceOrderedSpans,
                    sourceOrderedBlockIndex: index?.blockIndex, sourceOrderedSpanIndex: index?.spanIndex,
                    mermaidImageProvider: { MermaidImageRenderer.shared.image(for: $0, dark: dark) },
                    forTextStorage: true
                )
                assert(attributed.string.isLiterallyEqual(to: source))
                if initialDocument != nil {
                    textView.textStorage.setAttributedString(attributed)
                } else {
                    textView.applyRenderedAttributes(attributed, in: window)
                }
            }
        }
        let paintedRevision: UInt64
        if let initialDocument, let index {
            // An enclosing transaction may defer the notification, or an
            // observer may edit again while installing the document.
            guard parseCache.characterRevision == revision &+ 1,
                  parseCache.adoptOpenedDocument(initialDocument, index: index) else {
                scheduleRender()
                return
            }
            paintedRevision = parseCache.characterRevision
        } else {
            paintedRevision = revision
        }
        parseCache.didPaint(selection: selectedRange)
        lastRender = (paintedRevision, width, dark, imageBaseURL, revealsSelection)
        editingControls.refresh()
        textView.renderedIndex = parseCache.renderIndex
        textView.palette = renderSettings.palette

        let length = textView.textStorage.length
        let clamped = NSRange(
            location: min(selectedRange.location, length),
            length: min(selectedRange.length, max(0, length - min(selectedRange.location, length)))
        )
        if textView.selectedRange != clamped {
            textView.selectedRange = clamped
        }
        // UIKit would otherwise inherit the tiny clear font of a Markdown
        // separator, or the space above a heading.
        if clamped == NSRange(location: length, length: 0),
           length == 0 || source.last?.isNewline == true,
           MarkdownFinalLine.startsBodyText(after: document.blocks) {
            textView.typingAttributes = renderer.lastLineTypingAttributes(
                after: parsed.sourceOrderedBlocks, in: source as NSString
            )
        } else if clamped.length == 0, textView.gap(at: clamped.location) != nil {
            // The text of this line has just been deleted.
            textView.typingAttributes = renderer.bodyTypingAttributes
        }
        textView.bodyFontSize = CGFloat(renderSettings.bodyFontSize)
        textView.setNeedsOverlayRedraw()
    }

    /// The rendered point size includes Dynamic Type. Reader controls adjust the
    /// unscaled preference, just like the slider in Settings.
    var bodyFontSize: Double { renderSettings.bodyFontSize }

    func setBodyFontSize(_ size: Double) {
        let clamped = min(max(size, EditorPreferenceStore.minBodyFontSize), EditorPreferenceStore.maxBodyFontSize)
        if clamped != EditorPreferenceStore.bodyFontSize {
            EditorPreferenceStore.bodyFontSize = clamped
        }
        let scaled = EditorPreferenceStore.scaledBodyFontSize(clamped, compatibleWith: textView.traitCollection)
        updateRenderSettings(renderSettings.withBodyFontSize(scaled))
    }

    /// One-point text-size nudges and reset-to-default, shared by the options
    /// menu and the ⌘=/⌘-/⌘⇧0 shortcuts so both paths agree.
    func increaseBodyFontSize() { setBodyFontSize(EditorPreferenceStore.bodyFontSize + 1) }
    func decreaseBodyFontSize() { setBodyFontSize(EditorPreferenceStore.bodyFontSize - 1) }
    func resetBodyFontSize() { setBodyFontSize(EditorRenderSettings.default.bodyFontSize) }

    /// Applies new render settings (theme, size, fonts) while keeping the current
    /// syntax options — the reader-settings sheet's live-apply path.
    func updateRenderSettings(_ newSettings: EditorRenderSettings) {
        update(renderSettings: newSettings, syntaxOptions: syntaxOptions)
    }

    func update(renderSettings: EditorRenderSettings, syntaxOptions: MarkdownSyntaxOptions) {
        guard renderSettings != self.renderSettings || syntaxOptions != self.syntaxOptions else { return }
        if syntaxOptions != self.syntaxOptions {
            parseCache.reset(syntaxOptions: syntaxOptions)
        }
        self.renderSettings = renderSettings
        textView.backgroundColor = renderSettings.palette.color(.background)
        self.syntaxOptions = syntaxOptions
        self.renderer = MarkdownAttributeRenderer(
            settings: renderSettings,
            syntaxOptions: syntaxOptions,
            remoteImageProvider: renderSettings.loadsRemoteImages
                ? { MarkdownRemoteImageLoader.shared.image(for: $0) }
                : nil
        )
        connectPictureLoader()
        lastRender = nil
        applyRendering(preservingSelection: true)
    }

    // MARK: - UITextViewDelegate

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if let replacement = self.textView.literalReplacement {
            return range == replacement.range && text.isLiterallyEqual(to: replacement.text)
        }
        guard !isApplyingRendering else { return true }
        // During IME composition every structured edit stands down: a
        // replace() mid-composition destroys the marked text the input
        // method still owns (mirrors macOS's hasMarkedText gates).
        guard textView.markedTextRange == nil else { return true }
        // Undo and Redo replay recorded edits through this same question.
        guard textView.undoManager?.isUndoing != true, textView.undoManager?.isRedoing != true else { return true }
        let source = textView.textStorage.string
        if let typed = MarkdownTypingHelp.replacement(
            for: text, in: range, of: source as NSString, isProse: caretIsInProse,
            curlsApostrophes: smartPunctuationEnabled
        ) {
            apply(
                replacementRange: range, replacementString: typed,
                selectedAfter: NSRange(location: range.location + typed.utf16.count, length: 0)
            )
            return false
        }
        if text.isEmpty {
            setPendingInlineFormat(nil)
            if handleRenderedBlockDeletion(range, in: source as NSString) { return false }
            if deleteListItemCode(in: range) { return false }
        } else if typeListItemCode(text, over: range) {
            return false
        } else if pendingInlineFormat != nil {
            // The text goes in as typed and is enclosed when it settles.
            guard text.contains(where: \.isNewline) else { return true }
            setPendingInlineFormat(nil)
        }
        if replaceSelectedLines(in: range, with: text) { return false }
        if range.length > 0, text.isEmpty || MarkdownPairedDelimiterTyping.handles(text),
           replaceFormattedSelection(in: range, with: text) { return false }
        if text.isEmpty, protectsCalloutTitle(from: range, in: source) { return false }
        if text.isEmpty, let edit = lineBoundaryDeletionEdit(source: source, deletion: range) {
            applyRenumbering(edit)
            return false
        }
        if text.isEmpty, deleteFormattedText(in: range) { return false }

        guard let edit = structuredEdit(
            text: text,
            in: source,
            range: range,
            selection: textView.selectedRange,
            emphasisPair: pendingEmphasisPair
        ) else { return true }

        switch edit {
        case .block(let edit): apply(edit)
        case .renumber(let edit): applyRenumbering(edit)
        case .inline(let edit): apply(edit)
        case .delimiter(let plan):
            apply(plan.edit)
            pendingEmphasisPair = plan.emphasisPair
        }
        return false
    }

    func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
        typingHelp.update()
        return true
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        self.textView.clearSearchIndicator()
        hasEditingFocus = true
        scheduleRender(delay: 0)
        if restoredTableCell != nil {
            DispatchQueue.main.async { [weak self] in self?.reopenRestoredTableCell() }
        }
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        pendingEmphasisPair = nil
        setPendingInlineFormat(nil)
        editingControls.editingDidEnd()
        hasEditingFocus = false
        scheduleRender(delay: 0)
    }

    func textViewDidChange(_ textView: UITextView) {
        if !isApplyingRendering { pendingEmphasisPair = nil }
        self.textView.clearSearchIndicator()
        typingHelp.caretDidMove()
        guard !isApplyingRendering, !isReplacingSource, textView.markedTextRange == nil else { return }
        outlineAnchor = .selection
        if !isApplyingSourceEdit, encloseTextInPendingFormat() { return }
        onSourceChange?(textView.textStorage.string)
        if !isApplyingSourceEdit,
           renderer.needsImmediateATXHeadingRender(at: textView.selectedRange.location, in: textView.textStorage)
           || renderer.needsImmediateThematicBreakExit(at: textView.selectedRange.location, in: textView.textStorage) {
            applyRendering(preservingSelection: true)
        } else {
            scheduleRender()
        }
        onOutlineChange?()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !isApplyingRendering, !isReplacingSource, textView.markedTextRange == nil else { return }
        self.textView.moveCaretOutOfGap()
        if let pair = pendingEmphasisPair, textView.selectedRange != pair.caret {
            pendingEmphasisPair = nil
        }
        // Typing moves the caret too. Only a move without an edit gives up the format.
        if let pending = pendingInlineFormat, pending.revision == parseCache.characterRevision,
           textView.selectedRange != NSRange(location: pending.format.caret, length: 0) {
            pendingInlineFormat = nil
        }
        outlineAnchor = .selection
        // Reveal markup under the new caret position, debounced so caret moves
        // during typing don't each trigger a full re-render mid-input.
        scheduleRender()
        editingControls.refresh()
        typingHelp.caretDidMove()
        onOutlineChange?()
    }

    // MARK: - Edit application

    /// Publish only after a structural edit has rendered and settled its selection.
    func withSettledSourceEdit(_ edit: () -> Void) {
        if isReplacingSource {
            edit()
            return
        }
        let revision = parseCache.characterRevision
        isReplacingSource = true
        edit()
        isReplacingSource = false
        guard revision != parseCache.characterRevision else { return }
        outlineAnchor = .selection
        onSourceChange?(textView.textStorage.string)
        onOutlineChange?()
    }

    func applyInlineReplacements(
        _ replacements: [(range: NSRange, replacement: String)],
        selectedAfter: NSRange
    ) {
        for replacement in replacements.sorted(by: { $0.range.location > $1.range.location }) {
            replaceSourceCharacters(in: replacement.range, with: replacement.replacement)
        }
        textView.selectedRange = selectedAfter
        applyRendering(preservingSelection: true)
        onSourceChange?(textView.textStorage.string)
    }

    func apply(_ edit: MarkdownInlineEdit) {
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: edit.selectedRangeAfterEdit
        )
    }

    func apply(_ edit: MarkdownBlockEdit) {
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: edit.selectedRangeAfterEdit
        )
    }

    func apply(replacementRange: NSRange, replacementString: String, selectedAfter: NSRange) {
        // Programmatic edits (toolbar, checkbox, a11y toggle) can arrive
        // during IME composition; replace() under marked text is
        // version-dependent UIKit behavior. Commit the composition first so
        // the edit applies against settled text.
        if textView.markedTextRange != nil { textView.unmarkText() }
        guard replaceSourceCharacters(in: replacementRange, with: replacementString) else { return }
        // replace() fires textViewDidChange, which schedules a debounced
        // render; the synchronous render below makes it redundant.
        pendingRender?.cancel()
        let length = (textView.textStorage.string as NSString).length
        textView.selectedRange = NSRange(
            location: min(selectedAfter.location, length),
            length: min(selectedAfter.length, max(0, length - min(selectedAfter.location, length)))
        )
        applyRendering(preservingSelection: true)
    }

    /// Keeps native undo.
    @discardableResult
    private func replaceSourceCharacters(in range: NSRange, with replacement: String) -> Bool {
        guard let nativeRange = textRange(for: range) else { return false }
        pendingInlineFormat = nil
        let previous = isApplyingSourceEdit
        isApplyingSourceEdit = true
        defer { isApplyingSourceEdit = previous }
        textView.replace(nativeRange, withText: replacement)
        return true
    }

    private func textRange(for range: NSRange) -> UITextRange? {
        guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
              let end = textView.position(from: start, offset: range.length) else {
            return nil
        }
        return textView.textRange(from: start, to: end)
    }

    private func connectPictureLoader() {
        renderer.localImageLoader = { [localPictures] url, cache in localPictures.load(url, using: cache) }
    }

    static let renderedImageAvailableNotification = Notification.Name("himarkdown.renderedImageAvailable")

    @objc private func renderedImageBecameAvailable() {
        // The render inputs are unchanged but the image cache is not; drop
        // the identical-inputs memo or the skip guard eats this render and
        // the placeholder never paints over.
        lastRender = nil
        applyRendering(preservingSelection: true)
    }

    @objc private func applicationWillEnterForeground() {
        MermaidImageRenderer.shared.retryFailedRenders()
        MathJaxSVGRenderer.shared.retryFailedRenders()
        // Appearance can flip while backgrounded (auto light/dark at sunset); the
        // table-grid cache omits appearance, so drop the baked-color caches before
        // re-rendering or a stale-appearance grid survives the foreground.
        renderer.invalidateBakedColorImageCaches()
        lastRender = nil
        applyRendering(preservingSelection: true)
    }

    /// Re-renders for an appearance flip (mermaid bitmaps are theme-keyed
    /// and palette-derived overlay colors are sampled per render).
    ///
    /// The table-grid raster bakes cell text and fill colors into the image and
    /// is cached under a key that omits appearance (cells + alignments + width +
    /// scale). Without dropping that cache a light/dark flip reuses the prior
    /// appearance's grid, so a non-zebra body row — drawn with the old dark text
    /// on a now-dark background — reads as blank. Invalidate the baked-color
    /// caches (table grid + block/inline math) so the next render re-rasterizes
    /// in the new appearance's colors, mirroring the macOS appearance refresh.
    func traitAppearanceChanged() {
        renderer.invalidateBakedColorImageCaches()
        lastRender = nil
        applyRendering(preservingSelection: true)
    }

    /// Applies the structural replacement and its numbering repairs before
    /// presenting the final source and caret to the view and its observers.
    func applyRenumbering(_ edit: MarkdownBlockEdit) {
        if textView.markedTextRange != nil { textView.unmarkText() }
        let previousSource = textView.textStorage.string
        let previousDocument = parsedDocument(for: previousSource)
        isReplacingSource = true
        let didReplace = replaceSourceCharacters(in: edit.replacementRange, with: edit.replacementString)
        defer {
            isReplacingSource = false
            if didReplace {
                onSourceChange?(textView.textStorage.string)
                onOutlineChange?()
            }
        }
        guard didReplace else { return }

        let updatedSource = textView.textStorage.string
        var selection = edit.selectedRangeAfterEdit
        if let result = MarkdownOrderedListRenumber.renumberAfterEdit(
            edit,
            previousText: previousSource as NSString,
            previousBlocks: previousDocument.blocks,
            text: updatedSource as NSString,
            blocks: parsedDocument(for: updatedSource).blocks,
            selection: selection
        ) {
            for replacement in result.replacements.reversed() {
                replaceSourceCharacters(in: replacement.range, with: replacement.replacement)
            }
            selection = result.adjustedSelection
        }
        pendingRender?.cancel()
        outlineAnchor = .selection
        textView.selectedRange = selection.clamped(to: NSRange(location: 0, length: textView.textStorage.length))
        applyRendering(preservingSelection: true)
    }
}

extension MarkdownEditorController: AsyncRenderedImageObserver {
    func asyncRenderedImageDidBecomeAvailable() {
        lastRender = nil
        applyRendering(preservingSelection: true)
    }
}
