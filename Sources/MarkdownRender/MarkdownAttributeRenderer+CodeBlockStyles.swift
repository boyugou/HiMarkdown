import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    func codeBlockAttributes(
        isBody: Bool = false,
        background: MarkdownCodeBlockBackground? = nil
    ) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.25
        paragraph.paragraphSpacing = 1
        // Char-wrapping (not word) so a long unbroken token — a URL, path, or
        // minified line — still wraps instead of overflowing the fixed-width
        // code panel, matching IDE soft-wrap. `.byClipping` keeps long lines on
        // one (clipped) line when wrapping is off.
        paragraph.lineBreakMode = settings.wrapsCodeBlockLines ? .byCharWrapping : .byClipping
        // Inset text inside the panel that `MarkdownTextView` draws behind it.
        let gutter = settings.showsCodeBlockLineNumbers && isBody ? codeLineNumberGutterWidth : 0
        paragraph.headIndent = MarkdownCodeBlockMetrics.sourceHorizontalInset + gutter
        paragraph.firstLineHeadIndent = MarkdownCodeBlockMetrics.sourceHorizontalInset + gutter
        paragraph.tailIndent = -MarkdownCodeBlockMetrics.sourceHorizontalInset

        let codeFontForBlock = codeFont(ofSize: CGFloat(settings.bodyFontSize - 1.5))
        // Render a literal tab as the configured number of space-widths. Clearing
        // the default tab stops makes `defaultTabInterval` the sole tab metric, so
        // every tab column is exactly `codeBlockTabWidth` spaces wide.
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: codeFontForBlock]).width
        paragraph.tabStops = []
        paragraph.defaultTabInterval = spaceWidth * CGFloat(settings.codeBlockTabWidth)

        let attributes: [NSAttributedString.Key: Any] = [
            .font: codeFontForBlock,
            .foregroundColor: codeBlockForegroundColor(),
            .hiMarkdownCodeBlock: background ?? codeBlockBackground(),
            .paragraphStyle: paragraph
        ]

        return attributes
    }

    /// Unifies each fenced code block's panel decoration AFTER the main block
    /// loop, so it wins regardless of the order in which the block and its two
    /// `.fencedCodeDelimiter` lines were styled.
    ///
    /// Two block-ordering hazards make this a separate pass over the full
    /// `document.blocks` (source-scoped by `restrictedTo`) rather than inline work
    /// in the content block's case:
    ///
    /// 1. Background instance. The panel renderer groups the `.hiMarkdownCodeBlock`
    ///    runs by `blockOriginID`; the content block tags its whole range with one
    ///    instance (id = source location) while each delimiter line carries the
    ///    default instance (id 0). A full render styles `document.blocks` content
    ///    last, so the content's instance overwrites both fences and the block is
    ///    one panel. A partial (windowed) render styles blocks source-ordered, so
    ///    the closing delimiter runs after the content and re-stamps the closing
    ///    fence with the default instance — splitting it off the panel, which then
    ///    measured its interior padding against the now-excluded fence line and
    ///    collapsed top/bottom the moment the caret entered the block.
    /// 2. Fence spacing. The opening/closing fence paragraph spacing lives on the
    ///    delimiter lines and is likewise overwritten by source-ordered delimiter
    ///    styling.
    ///
    /// Re-stamping the unified background over the whole `sourceRange` and the
    /// fence spacing here, last, makes both render paths agree.
    func unifyFencedCodeBlockDecoration(
        to attributed: NSMutableAttributedString,
        blocks: [MarkdownBlock],
        restrictedTo: NSRange?
    ) {
        for block in blocks {
            guard case .fencedCodeBlock(let language) = block.kind else { continue }
            if let restrictedTo {
                if block.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(block.sourceRange, restrictedTo) { continue }
            }
            let clamped = NSIntersectionRange(block.sourceRange, NSRange(location: 0, length: attributed.length))
            guard clamped.length > 0 else { continue }
            // A fenced block rendered as a diagram or equation image is presented
            // transparently; strip any code background the delimiter styling left
            // on its fence lines so no panel, border, or label draws behind it.
            if fencedBlockRendersAsBlockImage(in: attributed, contentRange: block.contentRange) {
                attributed.removeAttribute(.hiMarkdownCodeBlock, range: clamped)
                continue
            }
            let blockBackground = codeBlockBackground(
                blockOriginID: block.sourceRange.location,
                language: language
            )
            attributed.addAttribute(.hiMarkdownCodeBlock, value: blockBackground, range: block.sourceRange)
            if let opening = block.markupRange { applyOpeningFenceSpacing(to: attributed, openingFence: opening) }
            if let closing = block.trailingMarkupRange { applyClosingFenceSpacing(to: attributed, closingFence: closing) }
        }
    }

    /// Adds breathing room above a fenced code block's opening fence line so the
    /// panel does not hug the block above it (notably a heading, whose trailing
    /// gap plus the collapsed blank separator is otherwise the only space). Only
    /// the opening fence line is affected; interior code lines keep their tight
    /// spacing. Preserves the code paragraph style already applied to that line.
    func applyOpeningFenceSpacing(to attributed: NSMutableAttributedString, openingFence markup: NSRange) {
        guard markup.length > 0, NSMaxRange(markup) <= attributed.length else { return }
        let base = (attributed.attribute(.paragraphStyle, at: markup.location, effectiveRange: nil) as? NSParagraphStyle)?
            .mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
        base.paragraphSpacingBefore = 14 * CGFloat(settings.bodyFontSize) / 17.0
        attributed.addAttribute(.paragraphStyle, value: base, range: markup)
    }

    /// Adds breathing room below a fenced code block's closing fence line so the
    /// panel does not hug the block that follows it (the interior code lines keep
    /// `paragraphSpacing = 1`, so without this the next paragraph abuts the
    /// panel). Only the closing fence line is affected; the gap falls below the
    /// panel since paragraph spacing is empty space outside the drawn background.
    func applyClosingFenceSpacing(to attributed: NSMutableAttributedString, closingFence markup: NSRange) {
        guard markup.length > 0, NSMaxRange(markup) <= attributed.length else { return }
        // An actively-edited Mermaid/`math` fence draws its diagram preview in the
        // gap below this line and reserved that gap as paragraph spacing
        // (`applyActiveMermaidPreviewIfNeeded`). Leave it intact — shrinking it to
        // the default code-block gap would let the preview overlap the next block.
        if attributed.attribute(.hiMarkdownMathPreview, at: markup.location, effectiveRange: nil) != nil { return }
        let base = (attributed.attribute(.paragraphStyle, at: markup.location, effectiveRange: nil) as? NSParagraphStyle)?
            .mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
        base.paragraphSpacing = 14 * CGFloat(settings.bodyFontSize) / 17.0
        attributed.addAttribute(.paragraphStyle, value: base, range: markup)
    }

    func mathBlockAttributes() -> [NSAttributedString.Key: Any] {
        return [
            .font: mathSourceFont(),
            .foregroundColor: mathBlockSourceColor(),
            .paragraphStyle: mathBlockSourceParagraphStyle()
        ]
    }

    var codeLineNumberGutterWidth: CGFloat { 38 }

    func mathSourceFont() -> PlatformFont {
        codeFont(ofSize: CGFloat(settings.bodyFontSize - 1.5), weight: .regular)
    }

    private func mathBlockSourceColor() -> PlatformColor {
        if settings.palette.theme.hex(for: .mathSource) != nil {
            return settings.palette.color(.mathSource)
        }
        if let prefersDark = settings.palette.theme.prefersDarkAppearance {
            return settings.palette.color(.text).withAlphaComponent(prefersDark ? 0.74 : 0.78)
        }
        return PlatformColor.dynamic { isDark in
            settings.palette.color(.text).withAlphaComponent(isDark ? 0.74 : 0.78)
        }
    }

    func codeLineNumberColor() -> PlatformColor {
        switch settings.codeBlockTheme {
        case .light:
            return PlatformColor.gray(white: 0.48, alpha: 1)
        case .dark:
            return PlatformColor.gray(white: 0.56, alpha: 1)
        case .auto:
            return settings.palette.color(.secondaryText).withAlphaComponent(0.82)
        }
    }

    private func codeBlockLabelColor() -> PlatformColor {
        switch settings.codeBlockTheme {
        case .light:
            return PlatformColor.gray(white: 0.48, alpha: 1)
        case .dark:
            return PlatformColor.gray(white: 0.58, alpha: 1)
        case .auto:
            // Full secondary-text strength: the extra 0.72 fade pushed the badge
            // toward invisible on low-contrast themes (e.g. Solstice).
            return settings.palette.color(.secondaryText)
        }
    }

    /// Draws a rendered Mermaid diagram over a ` ```mermaid ` block as a frozen
    /// presentation. The diagram replaces the block's content range with a single
    /// attachment glyph (on the content's first character); the remaining source
    /// is collapsed to a 1 pt clear, char-wrapping run so the literal Mermaid
    /// source stays intact without adding layout height. The whole content range
    /// is tagged `.hiMarkdownFrozenBlockMarkup` so the caret snaps out of it (a
    /// click never reveals the source and jolts the page); the source is edited
    /// through Source Code Mode. No-op when the provider has no image yet.
    /// Draws the cached Mermaid diagram over the fenced block's source as a frozen
    /// block image and returns `true`. Returns `false` (leaving the block as
    /// editable code) when the block is empty or the provider has no image yet (a
    /// diagram still rendering, or a syntax error). A `true` result means the
    /// block is presented as a transparent diagram, so the caller skips the code
    /// panel — see `unifyFencedCodeBlockDecoration`.
    @discardableResult
    func applyMermaidAttachmentIfAvailable(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        width: CGFloat,
        provider: (String) -> PlatformImage?
    ) -> Bool {
        let contentRange = block.contentRange
        guard contentRange.length > 0,
              NSMaxRange(contentRange) <= attributed.length else {
            return false
        }
        let diagramSource = (source as NSString).substring(with: contentRange)
        guard let image = provider(diagramSource), image.size.width > 0, image.size.height > 0 else {
            return false
        }

        // Mermaid diagrams render at a small natural size. The driver captures
        // them oversampled (2x), so the image's point size is already ~2x the
        // diagram; display it at up to the content width (capped at 680), which
        // fills the column and stays crisp because the raster has the extra
        // pixels. Clamping to the content width keeps a 2x raster from spilling
        // past a narrow column (e.g. iPhone), where the old fixed 680 cap drew the
        // diagram wider than the text and clipped it. `width <= 0` (callers that
        // don't supply one) falls back to the 680 cap.
        let renderedWidth = max(1, image.size.width)
        let widthCap = width > 0 ? min(width, 680) : 680
        let drawWidth = min(widthCap, renderedWidth)
        let drawScale = drawWidth / renderedWidth
        let drawSize = CGSize(width: ceil(renderedWidth * drawScale), height: ceil(image.size.height * drawScale))
        let anchorParagraph = NSMutableParagraphStyle()
        anchorParagraph.lineBreakMode = .byClipping
        anchorParagraph.maximumLineHeight = drawSize.height
        anchorParagraph.minimumLineHeight = drawSize.height
        // Gap above the diagram so it doesn't crowd the text line directly above
        // it. The collapsed source lines that follow the carrier carry no
        // height, so without this the image abuts the preceding paragraph.
        anchorParagraph.paragraphSpacingBefore = CGFloat(settings.bodyFontSize) * 0.75
        attributed.addAttributes([
            .hiMarkdownBlockImageGlyph: MarkdownBlockImageGlyph(image: image, drawSize: drawSize, alignment: .center),
            .foregroundColor: PlatformColor.clear,
            .font: PlatformFont.systemFont(ofSize: max(1, drawSize.height)),
            .paragraphStyle: anchorParagraph
        ], range: NSRange(location: contentRange.location, length: 1))

        // Not frozen: a caret entering the block activates it, and the renderer
        // shows the editable source instead of the diagram (see the
        // `.fencedCodeBlock` case). A click on the diagram lands the caret in the
        // block, opening it for editing; moving the caret out re-renders the
        // diagram.

        if contentRange.length > 1 {
            let collapsed = NSMutableParagraphStyle()
            collapsed.lineBreakMode = .byCharWrapping
            collapsed.maximumLineHeight = 0.01
            collapsed.minimumLineHeight = 0.01
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: 1),
                .paragraphStyle: collapsed
            ], range: NSRange(location: contentRange.location + 1, length: contentRange.length - 1))
        }
        return true
    }

    /// Routes an actively-edited `mermaid` / `math` fence to its preview-below
    /// installer, so the caret-inside source reveal shows a live diagram/equation
    /// below it (mirroring active `$$` math).
    func applyActiveFencedDiagramPreview(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        language: String?,
        source: String,
        mermaidImageProvider: ((String) -> PlatformImage?)?
    ) {
        switch language {
        case "mermaid":
            if let provider = mermaidImageProvider {
                applyActiveMermaidPreviewIfNeeded(to: attributed, block: block, source: source, provider: provider)
            }
        case "math":
            applyActiveMathFencePreviewIfNeeded(to: attributed, block: block, source: source)
        default:
            break
        }
    }

    /// While a `math` fence is being edited (its source shown as code), installs
    /// the rendered equation as a `.hiMarkdownMathPreview` preview below the source
    /// — the same edit-above / preview-below treatment as active `$$` math and
    /// active Mermaid. No-op when the equation does not render yet.
    func applyActiveMathFencePreviewIfNeeded(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String
    ) {
        // No preview-below host (iOS): leave the active fence as visible code
        // source with no reserved gap below it.
        guard drawsActiveMathBlockPreview else { return }
        guard let closing = block.trailingMarkupRange, closing.location != NSNotFound,
              NSMaxRange(closing) <= attributed.length,
              let preview = renderedMathPreview(for: block, source: source) else { return }
        let renderedWidth = max(1, preview.drawSize.width)
        let scale = min(680, renderedWidth) / renderedWidth
        let drawSize = CGSize(width: ceil(renderedWidth * scale), height: ceil(preview.drawSize.height * scale))

        let fenceLine = mathFenceParagraphRange(for: closing, in: attributed.string)
        guard fenceLine.length > 0 else { return }
        let paragraph: NSMutableParagraphStyle = (attributed.attribute(.paragraphStyle, at: fenceLine.location, effectiveRange: nil) as? NSParagraphStyle)
            .flatMap { $0.mutableCopy() as? NSMutableParagraphStyle } ?? NSMutableParagraphStyle()
        paragraph.paragraphSpacing = drawSize.height + 50
        attributed.addAttributes([
            .hiMarkdownMathPreview: MarkdownMathPreviewGlyph(image: preview.image, drawSize: drawSize),
            .paragraphStyle: paragraph
        ], range: fenceLine)
    }

    /// While a Mermaid block is being edited (its source shown as code), draws the
    /// rendered diagram as a live preview below the source — the edit-above /
    /// preview-below experience, reusing the active-math preview overlay. The
    /// diagram is installed as a `.hiMarkdownMathPreview` glyph on the closing
    /// fence with reserved paragraph spacing; `drawMathPreviews` then paints it in
    /// that gap, reading the code panel the active source already carries.
    func applyActiveMermaidPreviewIfNeeded(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        provider: (String) -> PlatformImage?
    ) {
        // No preview-below host (iOS): leave the active fence as visible code
        // source with no reserved gap below it.
        guard drawsActiveMathBlockPreview else { return }
        let contentRange = block.contentRange
        guard contentRange.length > 0, NSMaxRange(contentRange) <= attributed.length,
              let closing = block.trailingMarkupRange, closing.location != NSNotFound,
              NSMaxRange(closing) <= attributed.length else { return }
        guard let image = provider((source as NSString).substring(with: contentRange)),
              image.size.width > 0, image.size.height > 0 else { return }
        let renderedWidth = max(1, image.size.width)
        let drawWidth = min(680, renderedWidth)
        let scale = drawWidth / renderedWidth
        let drawSize = CGSize(width: ceil(renderedWidth * scale), height: ceil(image.size.height * scale))

        let fenceLine = mathFenceParagraphRange(for: closing, in: attributed.string)
        guard fenceLine.length > 0 else { return }
        let paragraph: NSMutableParagraphStyle = (attributed.attribute(.paragraphStyle, at: fenceLine.location, effectiveRange: nil) as? NSParagraphStyle)
            .flatMap { $0.mutableCopy() as? NSMutableParagraphStyle } ?? NSMutableParagraphStyle()
        // Same chrome budget as active math (panel pad + separator + image gap +
        // a bottom margin) so the diagram clears the next block.
        paragraph.paragraphSpacing = drawSize.height + 50
        attributed.addAttributes([
            .hiMarkdownMathPreview: MarkdownMathPreviewGlyph(image: image, drawSize: drawSize),
            .paragraphStyle: paragraph
        ], range: fenceLine)
    }

    /// Renders a fenced block whose language is a diagram or math format
    /// (`mermaid`, `math`) as a transparent block image over its source instead of
    /// code, and returns `true`; returns `false` for ordinary languages or when
    /// the image is not available yet (caller styles it as code). The panel-unify
    /// pass drops the code background for blocks this renders, so the diagram or
    /// equation blends into the page with no box or label.
    @discardableResult
    func applyFencedBlockImageIfNeeded(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        language: String?,
        source: String,
        width: CGFloat,
        mermaidImageProvider: ((String) -> PlatformImage?)?
    ) -> Bool {
        switch language?.lowercased() {
        case "mermaid":
            guard let provider = mermaidImageProvider else { return false }
            return applyMermaidAttachmentIfAvailable(to: attributed, block: block, source: source, width: width, provider: provider)
        case "math":
            // A `math`-tagged fence (the fenced-math convention) is display math.
            applyBlockMathAttachmentIfNeeded(to: attributed, block: block, source: source, width: width)
            guard fencedBlockRendersAsBlockImage(in: attributed, contentRange: block.contentRange) else { return false }
            // Freeze the rendered equation so a caret can't land in the concealed
            // LaTeX; the ``` fences are already frozen by the delimiter styling.
            attributed.addAttribute(.hiMarkdownFrozenBlockMarkup, value: true, range: block.contentRange)
            return true
        default:
            return false
        }
    }

    /// Whether a fenced block currently renders to a block image (Mermaid diagram
    /// or `math` equation) — its content carrier holds a block-image glyph. Such
    /// blocks are presented transparently, so the panel-unify pass leaves them
    /// without a code background, border, or language label.
    func fencedBlockRendersAsBlockImage(in attributed: NSAttributedString, contentRange: NSRange) -> Bool {
        guard contentRange.length > 0, NSMaxRange(contentRange) <= attributed.length else { return false }
        return attributed.attribute(.hiMarkdownBlockImageGlyph, at: contentRange.location, effectiveRange: nil) != nil
    }

    func codeBlockBackground(blockOriginID: Int = 0, language: String? = nil, leadingInset: CGFloat = 0) -> MarkdownCodeBlockBackground {
        MarkdownCodeBlockBackground(
            fill: codeBlockBackgroundColor(),
            border: codeBlockBorderColor(),
            labelColor: codeBlockLabelColor(),
            blockOriginID: blockOriginID,
            language: language,
            leadingInset: leadingInset
        )
    }

    private func codeBlockBorderColor() -> PlatformColor {
        switch settings.codeBlockTheme {
        case .light:
            return Self.daylightCodeBorder
        case .dark:
            return Self.midnightCodeBorder
        case .auto:
            return themedCodeBlockBorderColor()
        }
    }

    static let daylightCodeFill = PlatformColor.srgb(red: 0.965, green: 0.973, blue: 0.980, alpha: 1)   // #f6f8fa
    static let midnightCodeFill = PlatformColor.srgb(red: 0.086, green: 0.106, blue: 0.133, alpha: 1)    // #161b22
    static let daylightCodeBorder = PlatformColor.srgb(red: 0.816, green: 0.843, blue: 0.886, alpha: 1) // #d0d7de
    static let midnightCodeBorder = PlatformColor.srgb(red: 0.188, green: 0.212, blue: 0.239, alpha: 1)  // #30363d

    func codeBlockForegroundColor() -> PlatformColor {
        switch settings.codeBlockTheme {
        case .light:
            return PlatformColor.gray(white: 0.13, alpha: 1)
        case .dark:
            return PlatformColor.gray(white: 0.90, alpha: 1)
        case .auto:
            return settings.palette.color(.codeText)
        }
    }

    private func codeBlockBackgroundColor() -> PlatformColor {
        switch settings.codeBlockTheme {
        case .light:
            return Self.daylightCodeFill
        case .dark:
            return Self.midnightCodeFill
        case .auto:
            return settings.palette.color(.codeBackground)
        }
    }

    private func themedCodeBlockBorderColor() -> PlatformColor {
        if let prefersDark = settings.palette.theme.prefersDarkAppearance {
            return settings.palette.color(.secondaryText).withAlphaComponent(prefersDark ? 0.30 : 0.26)
        }
        return PlatformColor.dynamic { isDark in
            settings.palette.color(.secondaryText).withAlphaComponent(isDark ? 0.30 : 0.26)
        }
    }
}
