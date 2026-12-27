import MarkdownCore
import MarkdownRender
import PlatformKit
import UIKit

/// The iOS WYSIWYG text surface: a `UITextView` whose `textStorage.string` is
/// always the verbatim Markdown source, with the shared
/// `MarkdownAttributeRenderer` painting presentation as attributes *over* that
/// source (concealing markup, styling headings/emphasis/code, etc.). This is the
/// same source-fidelity contract the macOS editor upholds — no character is ever
/// inserted or removed for display.
///
/// It uses a TextKit 1 stack so the manually-drawn block overlays (list bullets,
/// task checkboxes, tables/math/image glyphs) can be positioned from
/// `NSLayoutManager` glyph geometry in `draw(_:)`, exactly as the macOS editor
/// does — the renderer marks those carriers with `hiMarkdown*` attributes and
/// the view paints them.
///
/// Editing behavior and the render pipeline live in `MarkdownEditorController`,
/// this view's delegate.
final class MarkdownTextView: UITextView {
    /// Grows display lines that host a taller-than-text inline glyph (inline math,
    /// emoji, ruby) so a tall expression does not overlap its neighbours. Retained
    /// here because `NSLayoutManager.delegate` is weak.
    private let inlineImageLayoutDelegate = MarkdownInlineImageLayoutDelegate()

    let parseCache: MarkdownEditorParseCache

    init(syntaxOptions: MarkdownSyntaxOptions = .default) {
        let textStorage = NSTextStorage()
        parseCache = MarkdownEditorParseCache(storage: textStorage, syntaxOptions: syntaxOptions)
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer()
        textContainer.widthTracksTextView = true
        textContainer.lineFragmentPadding = 0
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)
        super.init(frame: .zero, textContainer: textContainer)
        layoutManager.delegate = inlineImageLayoutDelegate

        backgroundColor = .systemBackground
        // Top/bottom breathing room nearer the Mac editor's 36pt page inset; the
        // 16pt default sat the first block tight under the navigation bar and read
        // as cramped. Sides are re-derived per width in layoutSubviews for column
        // centering, so only the vertical inset is fixed here.
        textContainerInset = UIEdgeInsets(top: 28, left: 12, bottom: 28, right: 12)
        // The caret decides about capitals, spelling and corrections; see MarkdownTypingHelp.
        typingHelp = .none
        smartDashesType = .no
        smartQuotesType = .no
        smartInsertDeleteType = .no

        // Checkbox taps toggle in place. The recognizer only receives
        // touches that land on a checkbox glyph (see the delegate gate), so
        // ordinary taps keep their caret-placement behavior untouched.
        let checkboxTap = UITapGestureRecognizer(target: self, action: #selector(handleCheckboxTap(_:)))
        checkboxTap.delegate = self
        addGestureRecognizer(checkboxTap)
        tableLongPress.addTarget(self, action: #selector(handleTableLongPress(_:)))
        tableLongPress.delegate = self
        addGestureRecognizer(tableLongPress)
        alwaysBounceVertical = true
        keyboardDismissMode = .interactive
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Body point size used to scale hand-drawn glyphs (bullets), read back from
    /// the renderer's base attributes the controller applies.
    var bodyFontSize: CGFloat = 17 {
        didSet { if bodyFontSize != oldValue { setNeedsLayout() } }
    }

    // MARK: - Hardware keyboard shortcuts

    /// Markdown formatting hooks invoked by hardware-keyboard shortcuts (iPad and
    /// iPhone with a keyboard). The controller wires these to its EditorKit edits.
    var onToggleBold: (() -> Void)?
    var onCommand: ((EditorKeyCommand) -> Void)?
    var onAppearanceChange: (() -> Void)?
    /// It is on the screen, for the first time or again.
    var onEnterWindow: (() -> Void)?
    /// Toggles the caret line's task checkbox, returning true when that line
    /// was a task item and the toggle applied. The controller wires this to its
    /// EditorKit edit; it backs the VoiceOver custom action in
    /// `MarkdownTextView+AccessibilityActions.swift`, and stays a stored
    /// property here because an extension cannot declare one. Leaving it nil
    /// withholds the action.
    var onAccessibilityToggleTask: (() -> Bool)?

    /// Builds the text VoiceOver should read for the whole editor, with every
    /// image's concealed `![alt](destination)` source replaced by its alt
    /// text — mirroring the macOS editor's `accessibilityAttributedString(for:)`
    /// override, adapted to the one property-level hook `UITextView` exposes
    /// (there is no per-range accessibility-string override point on iOS the
    /// way AppKit provides). Returning nil here falls back to UIKit's default,
    /// which reads `attributedText` verbatim.
    var onAccessibilitySpokenValue: (() -> NSAttributedString?)?

    override var accessibilityAttributedValue: NSAttributedString? {
        get { onAccessibilitySpokenValue?() ?? super.accessibilityAttributedValue }
        set { super.accessibilityAttributedValue = newValue }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            onAppearanceChange?()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onEnterWindow?() }
    }

    /// Called when a tap lands on a task checkbox glyph (character index of
    /// the marker). Returning true means the tap was consumed as a toggle.
    var onCheckboxTap: ((Int) -> Bool)?
    /// Called when a tap lands on a frozen table grid (view-coordinate
    /// point). Returning true means a cell editor opened.
    var onTableTap: ((CGPoint) -> Bool)?
    /// Called when a touch and hold lands on a frozen table grid.
    var onTableLongPress: ((CGPoint) -> Void)?
    let tableLongPress = UILongPressGestureRecognizer()
    /// Text entering over a selection whose ends fall inside hidden formatting.
    /// Returning true means the controller already made the edit.
    var onReplaceSelection: ((String) -> Bool)?
    var onBeginComposition: (() -> Void)?
    /// The keyboard has written something. Undo and Paste do not call this.
    var onTyping: (() -> Void)?
    /// Takes the up and down arrows and Escape while the list of names is open.
    var onNameListKey: ((_ key: String) -> Void)?
    /// The replacement that UIKit is making, while it makes it.
    var literalReplacement: (range: NSRange, text: String)?
    /// The find panel holds its searchable object weakly.
    var documentSearch: MarkdownDocumentSearch?
    /// Link activation while not editing: the gate decides whether a touch
    /// is a link tap (and should be consumed); the handler performs it.
    var onLinkTap: ((CGPoint) -> Bool)?
    var linkTapGate: ((CGPoint) -> Bool)?
    /// Called when a tap lands on a rendered `[toc]` row. Returning true means
    /// the editor scrolled to that heading.
    var onTOCTap: ((CGPoint) -> Bool)?
    var onToggleItalic: (() -> Void)?
    var onInsertLink: (() -> Void)?
    /// Returns true when the controller consumed clipboard content.
    var onPaste: ((UIPasteboard) -> Bool)?

    // Override UIKit's built-in rich-text actions so ⌘B / ⌘I wrap Markdown
    // delimiters (**, *) instead of applying font traits the source can't carry.
    override func toggleBoldface(_ sender: Any?) { onToggleBold?() }
    override func toggleItalics(_ sender: Any?) { onToggleItalic?() }
    override func toggleUnderline(_ sender: Any?) { onCommand?(.underline) }

    override func paste(_ sender: Any?) {
        if onPaste?(.general) != true { super.paste(sender) }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), isEditable, onPaste != nil, UIPasteboard.general.hasImages {
            return true
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override var keyCommands: [UIKeyCommand]? {
        // A focused table-cell field is a subview, so the responder chain
        // would find these commands and run structural edits under the open
        // editor (stale offsets, lost commits). Stand down while the cell
        // editor holds first responder.
        if subviews.contains(where: { $0 is TableCellField && $0.isFirstResponder }) {
            return nil
        }
        var commands: [UIKeyCommand] = []
        func add(_ title: String, _ input: String, _ flags: UIKeyModifierFlags, _ action: Selector) {
            let command = UIKeyCommand(
                title: NSLocalizedString(title, comment: ""),
                action: action,
                input: input,
                modifierFlags: flags
            )
            command.wantsPriorityOverSystemBehavior = true
            commands.append(command)
        }
        if onNameListKey != nil, markedTextRange == nil {
            for key in [UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow, UIKeyCommand.inputEscape] {
                let command = UIKeyCommand(input: key, modifierFlags: [], action: #selector(nameListCommand(_:)))
                command.wantsPriorityOverSystemBehavior = true
                commands.append(command)
            }
        }
        if selectedRange.length > 0, markedTextRange == nil {
            add("Copy as Plain Text", "c", [.command, .shift], #selector(copyPlainTextCommand))
        }
        add("Bold", "b", .command, #selector(boldCommand))
        add("Italic", "i", .command, #selector(italicCommand))
        add("Underline", "u", .command, #selector(underlineCommand))
        add("Insert Link", "k", .command, #selector(insertLinkCommand))
        add("Inline Code", "e", .command, #selector(inlineCodeCommand))
        add("Strikethrough", "x", [.command, .shift], #selector(strikethroughCommand))
        add("Highlight", "h", [.command, .shift], #selector(highlightCommand))
        // Control-command-M (not command-M) mirrors the Mac editor and avoids
        // any plain command-M conflict.
        add("Inline Math", "m", [.command, .control], #selector(inlineMathCommand))
        add("Code Block", "c", [.command, .alternate], #selector(codeBlockCommand))
        add("Math Block", "m", [.command, .alternate], #selector(mathBlockCommand))
        add("Clear Formatting", "\\", .command, #selector(clearFormattingCommand))
        add("Divider", "-", [.command, .alternate], #selector(thematicBreakCommand))
        add("Toggle Comment", "/", [.command, .alternate], #selector(toggleCommentCommand))
        add("Toggle Task Completion", "u", [.command, .shift], #selector(toggleTaskCheckboxCommand))
        add("Increase Indent", "]", .command, #selector(increaseIndentCommand))
        add("Decrease Indent", "[", .command, #selector(decreaseIndentCommand))
        add("Bulleted List", "u", [.command, .alternate], #selector(bulletListCommand))
        add("Numbered List", "o", [.command, .alternate], #selector(numberedListCommand))
        add("Task List", "t", [.command, .alternate], #selector(taskListCommand))
        add("Blockquote", "'", .command, #selector(blockquoteCommand))
        add("Find", "f", .command, #selector(findCommand))
        for level in 1...6 {
            add("Heading \(level)", "\(level)", .command, #selector(headingCommand(_:)))
        }
        add("Body Text", "0", .command, #selector(headingCommand(_:)))
        // Document-level shortcuts, so an attached keyboard drives New/Export/
        // text-size without first leaving the editor. Command-shift-E for Export
        // (plain command-E is Inline Code) and command-shift-0 for Reset Text Size
        // (plain command-0 is Body Text) sidestep the editor's own bindings; the
        // rest match the Mac editor's shortcuts exactly.
        add("New Document", "n", .command, #selector(newDocumentCommand))
        add("Export", "e", [.command, .shift], #selector(exportCommand))
        add("Larger Text", "=", .command, #selector(zoomInCommand))
        add("Larger Text", "+", .command, #selector(zoomInCommand))
        add("Smaller Text", "-", .command, #selector(zoomOutCommand))
        add("Reset Text Size", "0", [.command, .shift], #selector(resetZoomCommand))
        return commands
    }

    @objc func copyPlainTextCommand() { onCommand?(.copyPlainText) }
    @objc private func boldCommand() { onCommand?(.bold) }
    @objc private func italicCommand() { onCommand?(.italic) }
    @objc private func underlineCommand() { onCommand?(.underline) }
    @objc private func insertLinkCommand() { onInsertLink?() }
    @objc private func inlineCodeCommand() { onCommand?(.inlineCode) }
    @objc private func strikethroughCommand() { onCommand?(.strikethrough) }
    @objc private func highlightCommand() { onCommand?(.highlight) }
    @objc private func inlineMathCommand() { onCommand?(.inlineMath) }
    @objc private func codeBlockCommand() { onCommand?(.codeBlock) }
    @objc private func mathBlockCommand() { onCommand?(.mathBlock) }
    @objc private func clearFormattingCommand() { onCommand?(.clearFormatting) }
    @objc private func thematicBreakCommand() { onCommand?(.thematicBreak) }
    @objc private func toggleCommentCommand() { onCommand?(.toggleComment) }
    @objc private func toggleTaskCheckboxCommand() { onCommand?(.toggleTaskCheckbox) }
    @objc private func increaseIndentCommand() { onCommand?(.indent) }
    @objc private func decreaseIndentCommand() { onCommand?(.outdent) }
    @objc private func bulletListCommand() { onCommand?(.bulletList) }
    @objc private func numberedListCommand() { onCommand?(.numberedList) }
    @objc private func taskListCommand() { onCommand?(.taskList) }
    @objc private func blockquoteCommand() { onCommand?(.blockquote) }
    @objc private func findCommand() { onCommand?(.find) }
    @objc private func headingCommand(_ sender: UIKeyCommand) {
        guard let input = sender.input, let level = Int(input) else { return }
        onCommand?(.heading(level))
    }

    @objc private func nameListCommand(_ sender: UIKeyCommand) {
        if let key = sender.input { onNameListKey?(key) }
    }

    @objc private func newDocumentCommand() { onCommand?(.newDocument) }
    @objc private func exportCommand() { onCommand?(.export) }
    @objc private func zoomInCommand() { onCommand?(.zoomIn) }
    @objc private func zoomOutCommand() { onCommand?(.zoomOut) }
    @objc private func resetZoomCommand() { onCommand?(.resetZoom) }

    /// Parsed blocks of the current render, used to position block-level overlays
    /// (blockquote bars, thematic-break rules) that are driven by block ranges
    /// rather than per-character attributes.
    var renderedIndex: MarkdownEditorRenderIndex?
    var renderedBlocks: [MarkdownBlock] { renderedIndex?.blocks ?? [] }
    /// The theme of the last render, for what is drawn around the text.
    var palette = ThemePalette(theme: .system)
    /// Dimmed prompt drawn when the document is empty (matches the Mac editor's
    /// "Start writing in Markdown…"). Repaints on change.
    var placeholderText: String? { didSet { setNeedsDisplay() } }

    /// Sublayers that paint linked-image previews (`![alt](url)`). These are kept
    /// out of `draw(_:)`: a sole-line block image's carrier line also carries the
    /// concealed (often multi-KB base64 `data:`) source, and UITextView's
    /// TextKit-1 incremental redraw repaints only that line's baseline strip,
    /// which would clip an image drawn over the reserved height down to a sliver.
    /// A CALayer composites the full image regardless of the text view's redraw
    /// region; it scrolls with the content because it lives in the text view's
    /// (scroll view's) layer. Block glyphs (tables/math) stay in `draw(_:)` —
    /// their carriers are short lines that repaint whole.
    var imagePreviewLayers: [CALayer] = []

    func textRange(forSourceRange range: NSRange) -> UITextRange? {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length) else {
            return nil
        }
        return textRange(from: start, to: end)
    }

    private weak var searchIndicator: UIView?

    func clearSearchIndicator() {
        searchIndicator?.removeFromSuperview()
    }

    /// Briefly mark the visible part of a workspace search hit without taking
    /// the selection or writing highlight attributes into the document.
    func flashSearchMatch(_ match: NSRange) {
        clearSearchIndicator()
        let containerBounds = bounds.offsetBy(dx: -textContainerInset.left, dy: -textContainerInset.top)
        let glyphs = layoutManager.glyphRange(
            forBoundingRectWithoutAdditionalLayout: containerBounds,
            in: textContainer
        )
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let visible = NSIntersectionRange(match, characters)
        guard visible.length > 0, let range = textRange(forSourceRange: visible) else { return }
        let indicator = UIView(frame: bounds)
        indicator.bounds = bounds
        indicator.isUserInteractionEnabled = false
        indicator.accessibilityElementsHidden = true
        for selection in selectionRects(for: range) {
            let rect = selection.rect.intersection(bounds)
            guard !rect.isEmpty else { continue }
            let mark = UIView(frame: rect)
            mark.backgroundColor = UIColor.systemYellow.withAlphaComponent(0.4)
            mark.layer.cornerRadius = CornerRadius.mark
            indicator.addSubview(mark)
        }
        addSubview(indicator)
        searchIndicator = indicator
        UIView.animate(
            withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2,
            delay: 2,
            options: [.allowUserInteraction],
            animations: { indicator.alpha = 0 },
            completion: { _ in indicator.removeFromSuperview() }
        )
    }

    override func draw(_ rect: CGRect) {
        // Backgrounds first so the text paints over them, then the text, then
        // the foreground glyphs that replace concealed markup.
        drawQuotesAndCallouts(in: rect)
        drawCodeBlockPanels(in: rect)
        drawTextFills(in: rect)
        drawThematicBreaks(in: rect)
        drawPlaceholderIfNeeded()
        super.draw(rect)
        drawTableOfContents(in: rect)
        drawBulletGlyphs(in: rect)
        drawCheckboxGlyphs(in: rect)
        drawBlockImageGlyphs(in: rect)
        drawInlineImageGlyphs(in: rect)
        drawImagePreviews(in: rect)
    }

    /// Apply styles without replacing source characters. TextKit then preserves
    /// its selection and undo/redo history. Use one transaction per contiguous range.
    func applyRenderedAttributes(_ rendered: NSAttributedString, in range: NSRange) {
        guard range.length > 0 else { return }
        textStorage.beginEditing()
        rendered.enumerateAttributes(in: range, options: .longestEffectiveRangeNotRequired) { attributes, run, _ in
            textStorage.setAttributes(attributes, range: run)
        }
        textStorage.endEditing()
    }

    /// Repaints overlays after an attribute-only render (selection-driven reveal)
    /// that TextKit may not invalidate on its own.
    func setNeedsOverlayRedraw() {
        setNeedsDisplay()
    }

    /// The widest text column, so that lines stay readable on iPad and in large windows.
    /// Larger text gets a wider column, with as many characters in a line.
    var maxContentWidth: CGFloat { 40 * max(17, bodyFontSize) }

    var contentWidth: CGFloat {
        max(
            1,
            bounds.width - textContainerInset.left - textContainerInset.right
                - 2 * textContainer.lineFragmentPadding
        )
    }

    /// Called after the actual text-column width changes, so the controller can
    /// re-render block content (tables, math, images) to the new column width.
    var onContentWidthChange: (() -> Void)?
    /// The flag distinguishes a new wrap width from a moved or shorter viewport.
    var onTableCellViewportChange: ((_ contentWidthChanged: Bool) -> Void)?
    /// Called after every layout: the text has scrolled, or lines have moved without a scroll
    /// because the text above them got its layout.
    var onLayout: (() -> Void)?
    private var lastTableCellViewportSize: CGSize = .zero
    private var lastContentWidth: CGFloat?
    /// Where the caret was before it moved. See `moveCaretOutOfGap`.
    var lastCaretLocation = 0

    /// Makes the caret as tall as the text beside it. On the line of a drawn
    /// block, which is as tall as the block, the caret has the height of body
    /// text and sits at the top.
    override func caretRect(for position: UITextPosition) -> CGRect {
        var rect = super.caretRect(for: position)
        let offset = offset(from: beginningOfDocument, to: position)
        if let band = caretTextBand(at: offset, lineAround: rect.midY) {
            // UIKit's own caret extends one point past the text at each end.
            rect.origin.y = band.lowerBound - 1
            rect.size.height = band.upperBound - band.lowerBound + 2
        } else if rect.height > bodyFontSize * 3 {
            rect.size.height = bodyFontSize * 1.3
        }
        return rect
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Center a readable column: when the view is wider than the measure plus
        // a minimum gutter, inset both sides so the text column never exceeds
        // `maxContentWidth`. Narrow views keep a fixed comfortable margin.
        let minSide: CGFloat = 12
        let available = bounds.width
        let side: CGFloat
        if available - 2 * minSide > maxContentWidth {
            side = (available - maxContentWidth) / 2
        } else {
            side = minSide
        }
        let insetChanged = textContainerInset.left != side || textContainerInset.right != side
        if insetChanged {
            textContainerInset.left = side
            textContainerInset.right = side
        }
        let widthChanged = contentWidth != lastContentWidth
        let viewportChanged = bounds.size != lastTableCellViewportSize || insetChanged
        // Record geometry before callbacks, which can synchronously ask TextKit
        // to lay out again. Fixed gutters still change width on a narrow resize;
        // centered gutters can move while the wrap width stays exactly the same.
        lastContentWidth = contentWidth
        lastTableCellViewportSize = bounds.size
        if widthChanged || insetChanged { clearSearchIndicator() }
        if widthChanged { onContentWidthChange?() }
        if viewportChanged || widthChanged {
            onTableCellViewportChange?(widthChanged)
        }
        onLayout?()
    }
}

extension MarkdownTextView: UIGestureRecognizerDelegate {
    @objc func handleCheckboxTap(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: self)
        if let index = checkboxGlyphIndex(at: point) {
            _ = onCheckboxTap?(index)
            return
        }
        if onTOCTap?(point) == true { return }
        if onTableTap?(point) == true { return }
        _ = onLinkTap?(point)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === tableLongPress {
            if let touched = touch.view,
               subviews.contains(where: { $0 is TableCellField && touched.isDescendant(of: $0) }) { return false }
            return tableGlyphFrame(at: touch.location(in: self)) != nil
        }
        guard gestureRecognizer is UITapGestureRecognizer,
              gestureRecognizer.view === self else { return true }
        // Native selection, loupe, and caret taps inside the active cell belong
        // to its text view, not the table's tap-to-open recognizer.
        if let touched = touch.view,
           subviews.contains(where: { $0 is TableCellField && touched.isDescendant(of: $0) }) { return false }
        let point = touch.location(in: self)
        // Only glyph and link taps are consumed: checkboxes toggle, table
        // grids open a cell editor, and links open while not editing. The
        // table test deliberately matches the whole caret-skipping grid frame,
        // not just resolvable cells: a tap on a gridline/padding dead zone must
        // still be swallowed so the caret cannot seed inside the frozen rows
        // (there is no selection-snap to evict it afterwards). The handler then
        // opens the editor for a real cell and no-ops for a dead-zone tap.
        return checkboxGlyphIndex(at: point) != nil
            || tableOfContentsRow(at: point) != nil
            || tableGlyphFrame(at: point) != nil
            || linkTapGate?(point) == true
    }
}

/// Hardware-keyboard editor commands routed to the controller. Most are
/// document-content edits (formatting, structure); the trailing group is
/// document-level actions the controller forwards to its host so they stay
/// reachable while the editor holds first responder (the file browser and its
/// own key commands are a sibling split column, off the editor's responder
/// chain, so they never fire from here otherwise).
enum EditorKeyCommand {
    case copyPlainText
    case bold
    case italic
    case underline
    case inlineCode
    case strikethrough
    case highlight
    case inlineMath
    case codeBlock
    case mathBlock
    case clearFormatting
    case thematicBreak
    case toggleComment
    case toggleTaskCheckbox
    case bulletList
    case numberedList
    case taskList
    case blockquote
    case heading(Int)
    case indent
    case outdent
    case find
    // Document-level actions forwarded past the editor to its host.
    case newDocument
    case export
    case zoomIn
    case zoomOut
    case resetZoom
}
