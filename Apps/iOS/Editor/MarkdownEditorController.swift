import EditorKit
import MarkdownCore
import MarkdownExport
import MarkdownRender
import UIKit
import UniformTypeIdentifiers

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

    private var renderer: MarkdownAttributeRenderer
    private(set) var renderSettings: EditorRenderSettings
    private(set) var syntaxOptions: MarkdownSyntaxOptions

    /// Guards against the re-render feedback loop: applying styled output mutates
    /// the text view (and its selection), which would otherwise re-enter the
    /// delegate callbacks and recurse.
    private var isApplyingRendering = false
    private var isReplacingSource = false
    private var literalReplacement: (range: NSRange, text: String)?
    private var pendingEmphasisPair: MarkdownPairedDelimiterTyping.EmphasisPair?
    private var hasEditingFocus = false

    var parseCache: MarkdownEditorParseCache { textView.parseCache }
    /// Inputs that decide whether the last applied presentation can be reused.
    private var lastRender: (revision: UInt64, width: CGFloat, dark: Bool, imageBaseURL: URL?, revealsSelection: Bool)?
    var hasCurrentRenderedSource: Bool {
        lastRender?.revision == parseCache.characterRevision && !textView.textStorage.editedMask
            .contains(.editedCharacters)
    }

    /// The keyboard accessory bar, retained so its block-format buttons can be
    /// highlighted for the line the caret sits in.
    private weak var accessoryToolbar: MarkdownEditorAccessoryView?

    func parsedDocument(for source: String) -> ParsedMarkdown {
        parseCache.resolve(source).document
    }

    /// Coalesces rapid edits and selection changes into a render after input settles.
    private var pendingRender: DispatchWorkItem?
    /// The in-place table cell editor currently presented, if any.
    var activeCellField: TableCellField?
    var restoredTableCell: (selection: TableUndoSelection, revision: UInt64)?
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

    /// Inserts a Markdown image reference at the caret. The host supplies a
    /// relative file name or a self-contained image URL.
    func insertImageReference(destination: String, isPaste: Bool = false) {
        commitActiveCellEditor()
        let range = textView.selectedRange
        let markdown = "![](\(destination))"
        apply(
            replacementRange: range,
            replacementString: markdown,
            selectedAfter: NSRange(location: range.location + (isPaste ? markdown.utf16.count : 2), length: 0)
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

    func scrollToSourceLocation(_ location: Int) {
        textView.clearSearchIndicator()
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
        textView.backgroundColor = renderSettings.palette.color(.background)
        textView.delegate = self
        let toolbar = makeKeyboardToolbar()
        accessoryToolbar = toolbar
        textView.inputAccessoryView = toolbar
        textView.onContentWidthChange = { [weak self] in
            self?.applyRendering(preservingSelection: true)
        }
        textView.onTableCellViewportChange = { [weak self] contentWidthChanged in
            self?.reflowActiveCellEditorAfterResize(contentWidthChanged: contentWidthChanged)
        }
        // Hardware-keyboard formatting shortcuts (⌘B / ⌘I / ⌘K).
        textView.onToggleBold = { [weak self] in self?.toggleInlineStyle(.strong) }
        textView.onToggleItalic = { [weak self] in self?.toggleInlineStyle(.emphasis) }
        textView.onPaste = { [weak self] board in self?.paste(from: board) ?? false }
        textView.onInsertLink = { [weak self] in self?.wrapInLink() }
        textView.onCheckboxTap = { [weak self] index in
            guard let self else { return false }
            let target = self.commitActiveCellEditor(preservingLocation: index)
            return self.toggleCheckbox(atCharacterIndex: target)
        }
        textView.onTableTap = { [weak self] point in
            self?.beginTableCellEdit(at: point) ?? false
        }
        textView.onLinkTap = { [weak self] point in
            guard let self, let index = self.linkTapTarget(at: point) else { return false }
            let target = self.commitActiveCellEditor(preservingLocation: index)
            return self.openLink(atCharacterIndex: target)
        }
        textView.linkTapGate = { [weak self] point in
            self?.linkTapTarget(at: point) != nil
        }
        textView.onTOCTap = { [weak self] point in
            self?.scrollToTableOfContentsHeading(at: point) ?? false
        }
        textView.onAppearanceChange = { [weak self] in self?.traitAppearanceChanged() }
        textView.onAccessibilityToggleTask = { [weak self] in self?.toggleTaskCheckboxAtCaret() ?? false }
        textView.onAccessibilitySpokenValue = { [weak self] in self?.accessibilitySpokenValue() }
        textView.isFindInteractionEnabled = true
        textView.onCommand = { [weak self] command in
            guard let self else { return }
            switch command {
            case .copyPlainText: self.copySelectionAsPlainText()
            case .bold: self.toggleInlineStyle(.strong)
            case .italic: self.toggleInlineStyle(.emphasis)
            case .inlineCode: self.toggleInlineStyle(.code)
            case .strikethrough: self.toggleInlineStyle(.strikethrough)
            case .highlight: self.toggleInlineStyle(.highlight)
            case .inlineMath: self.toggleInlineStyle(.inlineMath)
            case .codeBlock: self.insertCodeBlock()
            case .mathBlock: self.insertMathBlock()
            case .clearFormatting: self.clearFormatting()
            case .thematicBreak: self.insertThematicBreak()
            case .toggleComment: self.toggleComment()
            case .toggleTaskCheckbox: self.toggleTaskCheckboxAtCaret()
            case .bulletList: self.toggleBulletList()
            case .numberedList: self.toggleNumberedList()
            case .taskList: self.toggleTaskList()
            case .blockquote: self.toggleBlockquote()
            case .heading(let level): self.setHeadingLevel(level)
            case .indent: self.indentSelection(.indent)
            case .outdent: self.indentSelection(.outdent)
            case .find: self.presentSystemFind()
            case .newDocument: self.onRequestNewDocument?()
            case .export: self.onRequestExport?()
            case .zoomIn: self.increaseBodyFontSize()
            case .zoomOut: self.decreaseBodyFontSize()
            case .resetZoom: self.resetBodyFontSize()
            }
        }
        textView.placeholderText = NSLocalizedString("Start writing in Markdown…", comment: "")
        // Re-render when an offscreen Mermaid/MathJax render lands, so the
        // image is painted in place of its placeholder. Notification-based:
        // a single-callback slot meant a second scene's controller stole the
        // hook and the first scene's placeholders never refreshed.
        MathSVGImageRenderer.install()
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
        MathSVGImageRenderer.shared.onImageAvailable = {
            NotificationCenter.default.post(
                name: MarkdownEditorController.renderedImageAvailableNotification,
                object: nil
            )
        }
        // Foregrounding retries diagrams that failed transiently (a cold-
        // start timeout was remembered for the app's lifetime) and re-renders
        // in case the appearance changed while backgrounded.
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification, object: nil
        )
    }

    private func copySelectionAsPlainText() {
        let range = textView.selectedRange
        guard textView.markedTextRange == nil, range.length > 0,
              MarkdownSelectionRangeValidator.isValid(range, sourceLength: textView.textStorage.length) else { return }
        let content = parseCache.textProjection().clipboardContent(in: [range])
        if content.isTabular {
            UIPasteboard.general.items = [[UTType.utf8PlainText.identifier: content.text,
                                           UTType.utf8TabSeparatedText.identifier: Data(content.text.utf8)]]
        } else {
            UIPasteboard.general.string = content.text
        }
    }

    // MARK: - Source

    var source: String {
        get { textView.textStorage.string }
        set { replaceSource(newValue) }
    }

    func replaceSource(_ newValue: String, prepared: MarkdownOpeningParse? = nil) {
        guard !newValue.isLiterallyEqual(to: textView.textStorage.string) else { return }
        pendingEmphasisPair = nil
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
        let windows = samePresentation ? parseCache.renderWindows(selection: selectedRange) : nil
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
                    mermaidImageProvider: { MermaidImageRenderer.shared.image(for: $0, dark: dark) }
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
        accessoryToolbar?.setActiveKeys(activeFormatKeys())
        textView.renderedIndex = parseCache.renderIndex
        textView.quoteBarColor = renderSettings.palette.color(.secondaryText).withAlphaComponent(0.55)
        textView.thematicRuleColor = renderSettings.palette.color(.secondaryText).withAlphaComponent(0.5)
        textView.headingDividerColor = renderSettings.palette.color(.secondaryText).withAlphaComponent(0.22)
        textView.tocAccentColor = renderSettings.palette.color(.accent)
        textView.alertPrefersDark = renderSettings.palette.theme.prefersDarkAppearance
        textView.quoteIndentStep = MarkdownAttributeRenderer.quoteIndentStep

        let length = textView.textStorage.length
        let clamped = NSRange(
            location: min(selectedRange.location, length),
            length: min(selectedRange.length, max(0, length - min(selectedRange.location, length)))
        )
        if textView.selectedRange != clamped {
            textView.selectedRange = clamped
        }
        // The empty final paragraph has no character of its own. UIKit would
        // otherwise inherit the tiny clear font of its Markdown separator.
        if clamped == NSRange(location: length, length: 0),
           length == 0 || textView.textStorage.attribute(
               .hiMarkdownParagraphSeparatorBlank,
               at: length - 1,
               effectiveRange: nil
           ) != nil {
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
        lastRender = nil
        applyRendering(preservingSelection: true)
    }

    // MARK: - UITextViewDelegate

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if let literalReplacement {
            return range == literalReplacement.range && text.isLiterallyEqual(to: literalReplacement.text)
        }
        guard !isApplyingRendering else { return true }
        // During IME composition every structured edit stands down: a
        // replace() mid-composition destroys the marked text the input
        // method still owns (mirrors macOS's hasMarkedText gates).
        guard textView.markedTextRange == nil else { return true }
        let source = textView.textStorage.string
        if text.isEmpty, selectFencedBlockBeforeDeleting(range, in: source as NSString) { return false }

        // Return: list/blockquote/code continuation and block finishing,
        // then the prose paragraph break — one Enter starts a new paragraph
        // instead of a soft break that renders as a space. Ordered-list
        // contexts renumber so the literal markers stay sequential.
        if text == "\n" {
            // Leading front matter is verbatim metadata: a `- tag` line takes a
            // plain newline, never a Markdown list continuation or paragraph
            // break. Mirrors the macOS Return gate.
            if !locationIsInLeadingFrontMatter(range.location, in: source) {
                if let ordinary = MarkdownBlockEditor.returnEdit(text: source, selectedRange: range) {
                    let edit = pendingEmphasisPair?
                        .returnEdit(in: source, selection: range, applying: ordinary) ?? ordinary
                    applyRenumbering(edit)
                    return false
                }
                if caretIsInProseBlock(at: range.location, source: source),
                   let ordinary = MarkdownBlockEditor.paragraphBreakReturnEdit(text: source, selectedRange: range) {
                    let edit = pendingEmphasisPair?
                        .returnEdit(in: source, selection: range, applying: ordinary) ?? ordinary
                    apply(
                        replacementRange: edit.replacementRange,
                        replacementString: edit.replacementString,
                        selectedAfter: edit.selectedRangeAfterEdit
                    )
                    return false
                }
            }
            if let edit = pendingEmphasisPair?.lineBreakEdit(in: source, selection: range) {
                apply(
                    replacementRange: edit.replacementRange,
                    replacementString: edit.replacementString,
                    selectedAfter: edit.selectedRangeAfterEdit
                )
                return false
            }
            return true
        }

        // Single-character deletion: the structured chain mirrors macOS.
        // The pre-change selection distinguishes backspace (caret at the
        // range's upper bound) from a hardware keyboard's forward delete
        // (caret at its location).
        if text.isEmpty, range.length == 1 {
            // Deleting a 1-character SELECTION (delete key or Cut) is a plain
            // deletion of exactly that character — routing it into the caret
            // chains removed list markers/pairs outside the selection.
            if textView.selectedRange.length > 0 { return true }
            let isForwardDelete = textView.selectedRange.location == range.location
                && textView.selectedRange.length == 0
            if isForwardDelete {
                let caret = NSRange(location: range.location, length: 0)
                if let edit = forwardDeletionEdit(source: source, caret: caret) {
                    apply(
                        replacementRange: edit.replacementRange,
                        replacementString: edit.replacementString,
                        selectedAfter: edit.selectedRangeAfterEdit
                    )
                    return false
                }
                return true
            }
            let caret = NSRange(location: NSMaxRange(range), length: 0)
            if let plan = pendingEmphasisPair?.backspacePlan(in: source, selection: caret) {
                applyDelimiterTypingPlan(plan)
                return false
            }
            if let edit = backwardDeletionEdit(source: source, caret: caret) {
                applyRenumbering(edit)
                return false
            }
            return true
        }

        // Directional quotes take precedence over straight auto-pairs in prose.
        // Selections still wrap, and literal regions keep their ordinary input.
        if smartPunctuationEnabled, range.length == 0,
           let sub = SmartPunctuation.substitution(
               forTyped: text,
               in: source as NSString,
               at: range.location,
               preferEmDashes: preferEmDashes
           ),
           typingRegion(at: range.location) == nil {
            let start = range.location - sub.replaceLengthBeforeCaret
            let replaceRange = NSRange(location: start, length: sub.replaceLengthBeforeCaret)
            apply(
                replacementRange: replaceRange,
                replacementString: sub.replacement,
                selectedAfter: NSRange(location: start + sub.replacement.utf16.count, length: 0)
            )
            return false
        }

        // Paired delimiters: insert a matching pair at the caret, wrap the
        // selection, or glide over an auto-inserted closer (`)`/`]`/`*`…).
        // Auto-pairing the emphasis characters inside math is suppressed
        // (LaTeX never uses `**`; the closer was an unwanted extra char).
        if MarkdownPairedDelimiterTyping.handles(text),
           !("*_".contains(text) && typingRegion(at: range.location) == .math),
           let plan = MarkdownPairedDelimiterTyping.plan(
               text: source,
               selectedRange: range,
               delimiter: text,
               emphasisPair: pendingEmphasisPair
           ) {
            applyDelimiterTypingPlan(plan)
            return false
        }

        if let edit = pendingEmphasisPair?.whitespaceEdit(in: source, selection: range, whitespace: text) {
            apply(
                replacementRange: edit.replacementRange,
                replacementString: edit.replacementString,
                selectedAfter: edit.selectedRangeAfterEdit
            )
            return false
        }

        return true
    }

    private func applyDelimiterTypingPlan(_ plan: MarkdownPairedDelimiterTyping.Plan) {
        let edit = plan.edit
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: edit.selectedRangeAfterEdit
        )
        pendingEmphasisPair = plan.emphasisPair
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
        hasEditingFocus = false
        scheduleRender(delay: 0)
    }

    func textViewDidChange(_ textView: UITextView) {
        if !isApplyingRendering { pendingEmphasisPair = nil }
        self.textView.clearSearchIndicator()
        guard !isApplyingRendering, !isReplacingSource, textView.markedTextRange == nil else { return }
        outlineAnchor = .selection
        onSourceChange?(textView.textStorage.string)
        if literalReplacement == nil,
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
        if let pair = pendingEmphasisPair, textView.selectedRange != pair.caret {
            pendingEmphasisPair = nil
        }
        outlineAnchor = .selection
        // Reveal markup under the new caret position, debounced so caret moves
        // during typing don't each trigger a full re-render mid-input.
        scheduleRender()
        accessoryToolbar?.setActiveKeys(activeFormatKeys())
        onOutlineChange?()
    }

    /// The block-format keys active for the line the caret sits on, so the
    /// toolbar can highlight the current heading/list/quote. Detection is by the
    /// line's leading marker (reliable and nesting-free); inline styles are not
    /// reflected.
    func activeBlockKeys() -> Set<String> {
        let ns = textView.textStorage.string as NSString
        guard ns.length > 0 else { return [] }
        let lineRange = ns.lineRange(for: NSRange(location: min(textView.selectedRange.location, ns.length), length: 0))
        var line = ns.substring(with: lineRange)
        if line.hasSuffix("\n") { line.removeLast() }

        var keys: Set<String> = []
        if MarkdownBlockMarkerParser.headingLevel(in: line) > 0 { keys.insert("heading") }
        if MarkdownBlockMarkerParser.blockquoteMarker(in: line) != nil { keys.insert("quote") }
        if MarkdownBlockMarkerParser.taskListMarker(in: line) != nil {
            keys.insert("task")
        } else if MarkdownBlockMarkerParser.unorderedListMarker(in: line) != nil {
            keys.insert("bullet")
        } else if MarkdownBlockMarkerParser.orderedListMarker(in: line) != nil {
            keys.insert("numbered")
        }
        return keys
    }

    /// The inline-style keys (bold/italic/code/strike) whose span contains the
    /// caret, consulting both the top-level spans and the nested-emphasis
    /// recovery so a caret inside `**bold _and italic_**` marks both.
    func activeInlineKeys() -> Set<String> {
        let length = textView.textStorage.length
        guard length > 0 else { return [] }
        let caret = min(textView.selectedRange.location, length)
        let parsed = parseCache.current()
        var keys: Set<String> = []
        for spans in [parsed.document.spans, parsed.nestedEmphasis] {
            for span in spans where NSLocationInRange(caret, span.sourceRange) {
                switch span.kind {
                case .strong: keys.insert("bold")
                case .emphasis: keys.insert("italic")
                case .strongEmphasis: keys.formUnion(["bold", "italic"])
                case .code: keys.insert("code")
                case .strikethrough: keys.insert("strike")
                default: break
                }
            }
        }
        return keys
    }

    /// Block- and inline-format keys for the line and span the caret sits in.
    private func activeFormatKeys() -> Set<String> {
        activeBlockKeys().union(activeInlineKeys())
    }

    // MARK: - Formatting commands (keyboard toolbar)

    /// Toggles an inline style (bold/italic/code/strikethrough) over the
    /// selection, applying the EditorKit edit and re-rendering.
    func toggleInlineStyle(_ style: MarkdownInlineStyle) {
        // A selection spanning lines wraps per line (markers stay outside
        // the delimiters; blank lines skip), matching macOS.
        let source = textView.textStorage.string
        // Inside math, bold/italic/strikethrough use LaTeX macros (\mathbf /
        // \mathit / \cancel) rather than Markdown `**`/`*`/`~~`, which are not
        // valid there. Mirrors the macOS in-math formatting branch; styles with
        // no math equivalent (code, highlight, inline math) return nil and fall
        // through to the normal handling below.
        if typingRegion(at: textView.selectedRange.location) == .math,
           let mathEdit = MarkdownMathInlineFormatEdit.edit(
               text: source, selectedRange: textView.selectedRange, style: style
           ) {
            apply(
                replacementRange: mathEdit.replacementRange,
                replacementString: mathEdit.replacementString,
                selectedAfter: mathEdit.selectedRangeAfterEdit
            )
            return
        }
        if let multiLine = MarkdownInlineEditor.multiLineWrapReplacements(
            text: source, selectedRange: textView.selectedRange, style: style
        ) {
            for replacement in multiLine.replacements.sorted(by: { $0.range.location > $1.range.location }) {
                replaceSourceCharacters(in: replacement.range, with: replacement.replacement)
            }
            textView.selectedRange = multiLine.selectedRangeAfterEdit
            applyRendering(preservingSelection: true)
            onSourceChange?(textView.textStorage.string)
            return
        }
        applyInlineEdit { source, range in
            MarkdownInlineEditor.edit(text: source, selectedRange: range, style: style)
        }
    }

    func wrapInLink() {
        // With a non-empty selection and a URL on the clipboard, wrap the
        // selection straight into a link to that URL (`[selection](url)`) instead
        // of an empty destination — the same convenience as the macOS Link
        // command. Otherwise fall back to the empty-destination scaffold.
        if textView.selectedRange.length > 0, let url = Self.supportedClipboardURLString() {
            applyInlineEdit { source, range in
                MarkdownInlineEditor.linkEdit(text: source, selectedRange: range, destination: url)
            }
            return
        }
        applyInlineEdit { source, range in
            MarkdownInlineEditor.linkEdit(text: source, selectedRange: range)
        }
    }

    /// The clipboard's plain-text payload when it is a supported absolute URL
    /// (http/https/mailto/file), for the Link command's auto-destination.
    /// Mirrors the macOS `supportedPastedURLString` scheme allow-list.
    private static func supportedClipboardURLString() -> String? {
        guard UIPasteboard.general.hasStrings,
              let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: pasted),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto", "file"].contains(scheme) else {
            return nil
        }
        return pasted
    }

    func setHeadingLevel(_ level: Int) {
        applyBlockEdit { source, range in
            MarkdownBlockEditor.headingEdit(text: source, selectedRange: range, level: level)
        }
    }

    /// Cycles the caret line's heading through paragraph -> H1 -> H2 -> H3 ->
    /// paragraph, so the single toolbar control reaches every common level
    /// (deeper headings can still be typed directly).
    func cycleHeading() {
        let next = currentHeadingLevel >= 3 ? 0 : currentHeadingLevel + 1
        setHeadingLevel(next)
    }

    /// The ATX heading level (0 for none) of the line the caret sits on.
    var currentHeadingLevel: Int {
        let ns = textView.textStorage.string as NSString
        let lineRange = ns.lineRange(for: NSRange(location: textView.selectedRange.location, length: 0))
        var line = ns.substring(with: lineRange)
        if line.hasSuffix("\n") { line.removeLast() }
        return MarkdownBlockMarkerParser.headingLevel(in: line)
    }

    func toggleBulletList() {
        applyRenumberedBlockEdit { MarkdownBlockEditor.unorderedListEdit(text: $0, selectedRange: $1) }
    }

    func toggleNumberedList() {
        applyRenumberedBlockEdit { MarkdownBlockEditor.orderedListEdit(text: $0, selectedRange: $1) }
    }

    func toggleTaskList() {
        applyBlockEdit { MarkdownBlockEditor.taskListEdit(text: $0, selectedRange: $1) }
    }

    func toggleBlockquote() {
        applyBlockEdit { MarkdownBlockEditor.blockquoteEdit(text: $0, selectedRange: $1) }
    }

    /// Moves selected list items one level using the same structure as the Mac editor.
    func indentSelection(_ direction: MarkdownBlockIndentationDirection) {
        guard typingRegion(at: textView.selectedRange.location) != .codeBlock else { return }
        applyRenumberedBlockEdit {
            MarkdownBlockEditor.indentationEdit(text: $0, selectedRange: $1, direction: direction)
        }
    }

    /// Wraps the selection (or inserts an empty scaffold) in a fenced code block.
    func insertCodeBlock() {
        applyBlockEdit { MarkdownBlockEditor.fencedCodeEdit(text: $0, selectedRange: $1) }
    }

    /// Wraps the selection (or inserts an empty scaffold) in a `$$` display-math block.
    func insertMathBlock() {
        applyBlockEdit { MarkdownBlockEditor.mathBlockEdit(text: $0, selectedRange: $1) }
    }

    /// Strips inline markup (bold, italic, code, links, …) from the selection,
    /// the keyboard counterpart (command-\) of the Mac editor's Clear Formatting.
    func clearFormatting() {
        applyBlockEdit {
            MarkdownClearFormatter.edit(text: $0, selectedRange: $1, document: self.parsedDocument(for: $0))
        }
    }

    /// Toggles the checkbox of the task-list item on the caret's line — the
    /// keyboard (Cmd+Shift+U) and VoiceOver counterpart of tapping the rendered
    /// checkbox glyph. No-op (returns false) when the caret isn't on a task line.
    @discardableResult
    func toggleTaskCheckboxAtCaret() -> Bool {
        let source = textView.textStorage.string
        let selection = textView.selectedRange
        guard let edit = MarkdownBlockEditor.taskListCompletionEditOnLine(
                  text: source,
                  characterLocation: selection.location
              ),
              !MarkdownBlockEditor.taskMarkerIsLiteral(edit.replacementRange, in: parsedDocument(for: source))
        else { return false }
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: selection
        )
        return true
    }

    /// VoiceOver reads a `UITextView`'s whole `accessibilityAttributedValue`
    /// as one unit (there is no per-range hook the way AppKit's
    /// `accessibilityAttributedString(for:)` provides), so every concealed
    /// construct's raw source in the current document — not just the ones
    /// near the caret — is replaced by `MarkdownAccessibleSpokenText`, the
    /// same substitution logic the macOS override uses. Image alt text is
    /// scoped to images that HAVE alt text: the macOS override falls back to
    /// a localized `L("Image")` placeholder for an empty-alt image, but iOS
    /// carries its own separate `.lproj` catalog and this project's
    /// convention requires a new key to land in every translated language at
    /// once — an empty-alt image is left unmodified rather than reading in
    /// English-only for every other locale. This still fixes the originally
    /// reported case (VoiceOver reading a `data:` URL's full base64 token
    /// character by character), since an image worth describing almost
    /// always carries alt text. Returns nil when there is nothing to
    /// substitute, so the caller falls back to UIKit's own default (reading
    /// `attributedText` verbatim) rather than doing a needless copy.
    func accessibilitySpokenValue() -> NSAttributedString? {
        let source = textView.textStorage.string as NSString
        let document = parsedDocument(for: source as String)
        let full = NSRange(location: 0, length: source.length)
        let substitutions = MarkdownAccessibleSpokenText.substitutions(
            in: document,
            source: source,
            containedIn: full,
            labels: .iOS
        )
        guard !substitutions.isEmpty else { return nil }
        let result = NSMutableAttributedString(attributedString: textView.attributedText)
        for substitution in substitutions.sorted(by: { $0.range.location > $1.range.location }) {
            guard NSMaxRange(substitution.range) <= result.length else { continue }
            result.replaceCharacters(in: substitution.range, with: substitution.spokenText)
        }
        return result
    }

    /// Inserts a thematic break (`---`) as its own block.
    func insertThematicBreak() {
        applyBlockEdit { MarkdownBlockEditor.thematicBreakEdit(text: $0, selectedRange: $1) }
    }

    /// Wraps the selection in an HTML comment (`<!-- … -->`), or toggles an
    /// existing one off — the keyboard counterpart of the Mac editor's command.
    func toggleComment() {
        applyInlineEdit { MarkdownInlineEditor.htmlCommentEdit(text: $0, selectedRange: $1) }
    }

    private func applyInlineEdit(_ make: (String, NSRange) -> MarkdownInlineEdit?) {
        let source = textView.textStorage.string
        guard let edit = make(source, textView.selectedRange) else { return }
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: edit.selectedRangeAfterEdit
        )
    }

    private func applyBlockEdit(_ make: (String, NSRange) -> MarkdownBlockEdit?) {
        let source = textView.textStorage.string
        guard let edit = make(source, textView.selectedRange) else { return }
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: edit.selectedRangeAfterEdit
        )
    }

    // MARK: - Find

    /// Presents the system find/replace panel (iOS 16 find interaction).
    func presentSystemFind() {
        textView.findInteraction?.presentFindNavigator(showingReplace: true)
    }

    // MARK: - Edit application

    /// Applies a pure edit plan as a real source mutation through the text input
    /// system so the undo manager and input session stay consistent, then
    /// re-renders and notifies the host of the new source.
    /// Inserts pasted text, first dropping invisible C0/C1/DEL control bytes
    /// that would otherwise land verbatim in the source (the same sanitizer the
    /// macOS plain-paste path runs). Routed through the programmatic-edit path
    /// rather than insertText so it bypasses the structured-typing handlers — a
    /// pasted "*" or "- " stays literal instead of auto-pairing or continuing a
    /// list. Tab/LF/CR are preserved.
    func pasteSanitized(_ raw: String) {
        commitActiveCellEditor()
        let sanitized = MarkdownPasteSanitizer.stripInvisibleControlCharacters(raw)
        let range = textView.selectedRange
        apply(
            replacementRange: range,
            replacementString: sanitized,
            selectedAfter: NSRange(location: range.location + (sanitized as NSString).length, length: 0)
        )
    }

    /// Sanitize-inserts `raw` at a specific source `location` (not the current
    /// caret) — the editor's drag-and-drop path uses this to drop plain text
    /// where it was released. Clamps the location into range, then runs the same
    /// invisible-control-byte sanitizer `pasteSanitized(_:)` applies.
    func pasteSanitizedAtDropLocation(_ raw: String, at location: NSRange) {
        let offset = commitActiveCellEditor(preservingLocation: location.location)
        let length = (textView.textStorage.string as NSString).length
        let clamped = NSRange(location: min(max(0, offset), length), length: 0)
        textView.selectedRange = clamped
        pasteSanitized(raw)
    }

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

    /// UIKit may propose smart punctuation inside a programmatic replacement,
    /// even with smart dashes disabled if the keyboard belongs to another view.
    /// Keep native undo and accept only the exact Markdown edit being applied.
    @discardableResult
    private func replaceSourceCharacters(in range: NSRange, with replacement: String) -> Bool {
        guard let nativeRange = textRange(for: range) else { return false }
        let previous = literalReplacement
        literalReplacement = (range, replacement)
        defer { literalReplacement = previous }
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
        MathSVGImageRenderer.shared.retryFailedRenders()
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

    // MARK: - Structured-edit helpers (macOS parity)

    /// Whether the caret's line is plain prose (paragraph/heading) in the live parse.
    /// Only these lines take the paragraph-break Return.
    private func caretIsInProseBlock(at location: Int, source: String) -> Bool {
        let ns = source as NSString
        guard location >= 0, location <= ns.length else { return false }
        let probe = min(location, max(0, ns.length - 1))
        let lineRange = ns.lineRange(for: NSRange(location: probe, length: 0))
        if ns.substring(with: lineRange).drop(while: { $0 == " " || $0 == "\t" }).first == "|" {
            return false
        }
        var inProse = false
        for block in parseCache.current().document.blocks where NSLocationInRange(
            lineRange.location,
            block.sourceRange
        ) {
            switch block.kind {
            case .paragraph, .heading: inProse = true
            case .blank: continue
            default: return false
            }
        }
        return inProse
    }

    private func backwardDeletionEdit(source: String, caret: NSRange) -> MarkdownBlockEdit? {
        if let edit = MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(text: source, selectedRange: caret),
           !parseCache.current().document.overlapsLiteralSource(edit.replacementRange) {
            return edit
        }
        if typingRegion(at: caret.location) != .codeBlock,
           let pair = MarkdownInlineEditor.emptyPairDeletionEdit(text: source, selectedRange: caret, protectedSpans: {
               let parsed = self.parseCache.current()
               return parsed.document.spans + parsed.nestedEmphasis
           }) {
            return MarkdownBlockEdit(
                replacementRange: pair.replacementRange,
                replacementString: pair.replacementString,
                selectedRangeAfterEdit: pair.selectedRangeAfterEdit
            )
        }
        if let edit = MarkdownBlockEditor.listMarkerBackspaceEdit(text: source, selectedRange: caret),
           !parseCache.current().document.overlapsLiteralSource(edit.replacementRange) {
            return edit
        }
        if let edit = MarkdownBlockEditor.quoteOrHeadingMarkerBackspaceEdit(text: source, selectedRange: caret),
           !parseCache.current().document.overlapsLiteralSource(edit.replacementRange) {
            return edit
        }
        return MarkdownParagraphMerge.backwardDeletionEdit(
            blocks: parseCache.current().document.blocks, source: source, caretLocation: caret.location
        )
    }

    private func forwardDeletionEdit(source: String, caret: NSRange) -> MarkdownBlockEdit? {
        if typingRegion(at: caret.location) != .codeBlock,
           let pair = MarkdownInlineEditor.emptyPairForwardDeletionEdit(
               text: source,
               selectedRange: caret,
               protectedSpans: {
                   let parsed = self.parseCache.current()
                   return parsed.document.spans + parsed.nestedEmphasis
               }
           ) {
            return MarkdownBlockEdit(
                replacementRange: pair.replacementRange,
                replacementString: pair.replacementString,
                selectedRangeAfterEdit: pair.selectedRangeAfterEdit
            )
        }
        return MarkdownParagraphMerge.forwardDeletionEdit(
            blocks: parseCache.current().document.blocks, source: source, caretLocation: caret.location
        )
    }

    /// Applies the structural replacement and its numbering repairs before
    /// presenting the final source and caret to the view and its observers.
    private func applyRenumbering(_ edit: MarkdownBlockEdit) {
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

    /// Whether `location` sits inside a leading front-matter block — verbatim
    /// metadata that structured Return continuations and list/task toggles must
    /// not rewrite as Markdown. Mirrors the macOS `locationIsInLeadingFrontMatter`.
    private func locationIsInLeadingFrontMatter(_ location: Int, in source: String) -> Bool {
        let end = MarkdownFrontMatter.leadingBlockEnd(in: source as NSString)
        return end > 0 && location < end
    }

    private func applyRenumberedBlockEdit(_ make: (String, NSRange) -> MarkdownBlockEdit?) {
        let source = textView.textStorage.string
        // List/task toggles must not rewrite leading front matter (verbatim
        // metadata), matching the macOS list-command gates.
        guard !locationIsInLeadingFrontMatter(textView.selectedRange.location, in: source) else { return }
        guard let edit = make(source, textView.selectedRange) else { return }
        applyRenumbering(edit)
    }

    // MARK: - Checkbox taps

    /// Toggles a task checkbox when `location` falls on its glyph's marker
    /// range; returns false when the tap is ordinary text.
    func toggleCheckbox(atCharacterIndex location: Int) -> Bool {
        let storage = textView.textStorage
        guard location >= 0, location < storage.length,
              storage.attribute(.hiMarkdownCheckboxGlyph, at: location, effectiveRange: nil) != nil,
              let edit = MarkdownBlockEditor.taskListCompletionEdit(
                  text: storage.string, characterLocation: location
              ) else {
            return false
        }
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: edit.selectedRangeAfterEdit
        )
        Haptics.created()
        return true
    }
}

extension MarkdownEditorController: AsyncRenderedImageObserver {
    func asyncRenderedImageDidBecomeAvailable() {
        lastRender = nil
        applyRendering(preservingSelection: true)
    }
}
