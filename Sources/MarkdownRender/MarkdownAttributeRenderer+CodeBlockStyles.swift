import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    var codeBlockFont: PlatformFont { codeFont(ofSize: metrics.bodySize - 1.5) }

    /// The look of the characters. `applyCodePanels` lays the lines out.
    func codeBlockAttributes() -> [NSAttributedString.Key: Any] {
        [.font: codeBlockFont, .foregroundColor: codeBlockForegroundColor()]
    }

    func mathBlockAttributes() -> [NSAttributedString.Key: Any] {
        return [
            .font: mathSourceFont(),
            .foregroundColor: mathBlockSourceColor(),
            .paragraphStyle: mathBlockSourceParagraphStyle()
        ]
    }

    var codeLineNumberGutterWidth: CGFloat {
        let gutter = metrics.lineNumberWidth
        let required = gutter + 2 * metrics.codeInset + metrics.minimumCodeWidth
        return columnWidth > 0 && columnWidth < required ? 0 : gutter
    }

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
            return PlatformColor.gray(white: 0.42, alpha: 1)
        case .dark:
            return PlatformColor.gray(white: 0.58, alpha: 1)
        case .auto:
            return settings.palette.color(.secondaryText)
        }
    }

    private func codeBlockLabelColor() -> PlatformColor {
        switch settings.codeBlockTheme {
        case .light:
            return PlatformColor.gray(white: 0.42, alpha: 1)
        case .dark:
            return PlatformColor.gray(white: 0.58, alpha: 1)
        case .auto:
            return settings.palette.color(.secondaryText)
        }
    }

    /// Shows the drawing of a ` ```mermaid ` block in place of its text and returns `true`. The first
    /// character carries the drawing, and the rest of the text takes no room. Returns `false` when there
    /// is no drawing: the block is empty, has a mistake, or its diagram is not drawn yet. The block then
    /// shows its code.
    @discardableResult
    func applyDiagramIfAvailable(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        width: CGFloat,
        provider: (String) -> DiagramPicture?
    ) -> Bool {
        let contentRange = block.contentRange
        guard contentRange.length > 0,
              NSMaxRange(contentRange) <= attributed.length,
              let picture = provider(block.fencedCodeText(in: source as NSString)) else {
            return false
        }

        // The text of a diagram has the size of the text around it. One that is wider than the
        // column becomes smaller, and none becomes larger.
        let drawWidth = width > 0 ? min(width, picture.size.width) : picture.size.width
        let drawSize = CGSize(
            width: ceil(drawWidth), height: ceil(picture.size.height * drawWidth / picture.size.width)
        )
        let anchorParagraph = NSMutableParagraphStyle()
        anchorParagraph.lineBreakMode = .byClipping
        anchorParagraph.maximumLineHeight = drawSize.height
        anchorParagraph.minimumLineHeight = drawSize.height
        attributed.addAttributes([
            .hiMarkdownBlockImageGlyph: MarkdownBlockImageGlyph(diagram: picture, drawSize: drawSize),
            .foregroundColor: PlatformColor.clear,
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize)),
            .paragraphStyle: anchorParagraph
        ], range: MarkdownRenderRange.firstCharacter(of: contentRange, in: attributed.string as NSString))

        // Not frozen: a caret entering the block activates it, and the renderer
        // shows the editable source instead of the diagram (see the
        // `.fencedCodeBlock` case). A click on the diagram lands the caret in the
        // block, opening it for editing; moving the caret out re-renders the
        // diagram.

        let rest = MarkdownRenderRange.afterFirstCharacter(of: contentRange, in: attributed.string as NSString)
        if rest.length > 0 {
            let collapsed = NSMutableParagraphStyle()
            collapsed.lineBreakMode = .byCharWrapping
            collapsed.maximumLineHeight = 0.01
            collapsed.minimumLineHeight = 0.01
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: 1),
                .paragraphStyle: collapsed
            ], range: rest)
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
        width: CGFloat,
        diagramProvider: ((String) -> DiagramPicture?)?
    ) {
        // No preview-below host (iOS): show the editable source without a gap.
        guard drawsActiveMathBlockPreview,
              let closing = block.trailingMarkupRange, closing.location != NSNotFound,
              NSMaxRange(closing) <= attributed.length else { return }
        let artwork: MarkdownGlyphArtwork
        let naturalSize: CGSize
        switch language {
        case "mermaid":
            let content = block.contentRange
            guard content.length > 0, NSMaxRange(content) <= attributed.length,
                  let picture = diagramProvider?(block.fencedCodeText(in: source as NSString)) else { return }
            artwork = .diagram(picture)
            naturalSize = picture.size
        case "math":
            guard let rendered = renderedMathPreview(for: block, source: source) else { return }
            artwork = .formula(rendered.formula)
            naturalSize = rendered.drawSize
        default:
            return
        }

        let drawSize = activeDiagramPreviewSize(naturalSize, columnWidth: width)
        let fenceLine = mathFenceParagraphRange(for: closing, in: attributed.string)
        guard fenceLine.length > 0 else { return }
        let paragraph: NSMutableParagraphStyle = (attributed.attribute(
            .paragraphStyle,
            at: fenceLine.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)
            .flatMap { $0.mutableCopy() as? NSMutableParagraphStyle } ?? NSMutableParagraphStyle()
        // The bottom of the panel, a separator line and the space around it, as in active math.
        paragraph.paragraphSpacing = codeBottomPadding + 18 + drawSize.height
        attributed.addAttributes([
            .hiMarkdownMathPreview: MarkdownMathPreviewGlyph(artwork: artwork, drawSize: drawSize),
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
        diagramProvider: ((String) -> DiagramPicture?)?
    ) -> Bool {
        switch language?.lowercased() {
        case "mermaid":
            guard let provider = diagramProvider else { return false }
            return applyDiagramIfAvailable(
                to: attributed,
                block: block,
                source: source,
                width: width,
                provider: provider
            )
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

    func codeBlockBackground(
        blockOriginID: Int = 0,
        language: String? = nil,
        leadingInset: CGFloat = 0,
        trailingInset: CGFloat = 0,
        verticalPadding: CGFloat? = nil
    ) -> MarkdownCodeBlockBackground {
        MarkdownCodeBlockBackground(
            fill: codeBlockBackgroundColor(),
            border: codeBlockBorderColor(),
            labelColor: codeBlockLabelColor(),
            blockOriginID: blockOriginID,
            language: language,
            leadingInset: leadingInset,
            trailingInset: trailingInset,
            topPadding: verticalPadding ?? codeTopPadding,
            bottomPadding: verticalPadding ?? codeBottomPadding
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

    func themedCodeBlockBorderColor() -> PlatformColor {
        if let prefersDark = settings.palette.theme.prefersDarkAppearance {
            return settings.palette.color(.secondaryText).withAlphaComponent(prefersDark ? 0.22 : 0.18)
        }
        return PlatformColor.dynamic { isDark in
            settings.palette.color(.secondaryText).withAlphaComponent(isDark ? 0.22 : 0.18)
        }
    }
}
