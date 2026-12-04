import PlatformKit
import MarkdownCore

public struct MarkdownAttributeRenderer {
    /// Font size applied to concealed markup characters. Small enough that even
    /// a long concealed run (a link's full target) collapses to imperceptible
    /// laid-out width, while staying nonzero so TextKit treats it as ordinary
    /// (if invisible) text rather than a zero-metrics edge case.
    public static let concealedMarkupFontSize: CGFloat = 0.01

    public let parser: MarkdownParser
    public let settings: EditorRenderSettings
    public let syntaxOptions: MarkdownSyntaxOptions
    public let imageCache: MarkdownImageCache
    public let tableGridImageCache: MarkdownTableGridImageCache
    public let blockMathImageCache: MarkdownBlockMathImageCache
    public let inlineMathImageCache: MarkdownInlineMathImageCache
    public let inlineGlyphImageCache: MarkdownInlineGlyphImageCache
    /// Synchronous cache probe for an `http`/`https` image; see `MarkdownRemoteImageLoader`.
    public let remoteImageProvider: ((String) -> PlatformImage?)?
    /// Directory that absolute-rooted image paths resolve against (front-matter `root-url`).
    /// Set per render because it tracks the document text; nil keeps `/`-paths at the filesystem root.
    public var imageRootURL: URL?

    /// Whether an actively-edited math/diagram block draws the macOS "preview
    /// below the source" (reserved gap + `$$` concealment). A host that does not
    /// paint it (iOS) sets this false so the active block has no dead band.
    public var drawsActiveMathBlockPreview = true

    public init(
        settings: EditorRenderSettings = .default,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageCache: MarkdownImageCache = MarkdownImageCache(),
        tableGridImageCache: MarkdownTableGridImageCache = MarkdownTableGridImageCache(),
        blockMathImageCache: MarkdownBlockMathImageCache = MarkdownBlockMathImageCache(),
        inlineMathImageCache: MarkdownInlineMathImageCache = MarkdownInlineMathImageCache(),
        inlineGlyphImageCache: MarkdownInlineGlyphImageCache = MarkdownInlineGlyphImageCache(),
        remoteImageProvider: ((String) -> PlatformImage?)? = nil
    ) {
        self.settings = settings
        self.syntaxOptions = syntaxOptions
        self.imageCache = imageCache
        self.tableGridImageCache = tableGridImageCache
        self.blockMathImageCache = blockMathImageCache
        self.inlineMathImageCache = inlineMathImageCache
        self.inlineGlyphImageCache = inlineGlyphImageCache
        self.remoteImageProvider = remoteImageProvider
        self.parser = MarkdownParser(syntaxOptions: syntaxOptions)
    }

    public func render(
        _ text: String,
        width: CGFloat,
        activeRanges: [NSRange] = [],
        imageBaseURL: URL? = nil,
        focusMode: Bool = false,
        activeLineHighlight: Bool = false
    ) -> NSAttributedString {
        let document = parser.parse(text)
        return render(document: document, width: width, activeRanges: activeRanges, imageBaseURL: imageBaseURL, focusMode: focusMode, activeLineHighlight: activeLineHighlight)
    }

    public func parse(_ text: String) -> ParsedMarkdown {
        parser.parse(text)
    }

    public func render(
        document: ParsedMarkdown,
        width: CGFloat,
        activeRanges: [NSRange] = [],
        imageBaseURL: URL? = nil,
        focusMode: Bool = false,
        activeLineHighlight: Bool = false,
        nestedEmphasisSpans: [MarkdownSpan]? = nil,
        nestedLinkSpans: [MarkdownSpan]? = nil,
        sourceOrderedNestedEmphasisSpans: [MarkdownSpan]? = nil,
        sourceOrderedNestedLinkSpans: [MarkdownSpan]? = nil,
        linkedImageSpans: [MarkdownParser.LinkedImage]? = nil,
        sourceOrderedLinkedImageSpans: [MarkdownParser.LinkedImage]? = nil,
        restrictedTo: NSRange? = nil,
        sourceOrderedBlocks: [MarkdownBlock]? = nil,
        sourceOrderedSpans: [MarkdownSpan]? = nil,
        sourceOrderedBlockIndex: MarkdownSourceRangeIndex? = nil,
        sourceOrderedSpanIndex: MarkdownSourceRangeIndex? = nil,
        mermaidImageProvider: ((String) -> PlatformImage?)? = nil,
        literalTableCaret: Int? = nil
    ) -> NSAttributedString {
        let attributed = NSMutableAttributedString(string: document.source)
        let fullRange = NSRange(location: 0, length: attributed.length)
        let activeRanges = sanitizedActiveRanges(activeRanges, sourceLength: fullRange.length)
        let visibilityPolicy = MarkupVisibilityPolicy(activeRanges: activeRanges,
                                                       revealsSimpleBlockMarkupOnFocus: settings.revealsSimpleBlockMarkupOnFocus,
                                                       literalTableCaret: literalTableCaret)
        let orderedBlocks = sourceOrderedBlocks ?? MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        let orderedSpans = sourceOrderedSpans ?? (restrictedTo == nil
            ? document.spans : MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans))
        // Host-provided indexes must describe these same ordered arrays. A host
        // without cached indexes builds each once for all passes in this render.
        let blockIndex = restrictedTo.map { _ in
            sourceOrderedBlockIndex ?? MarkdownSourceRangeIndex(sourceOrderedRanges: orderedBlocks.map(\.sourceRange))
        }
        let spanIndex = restrictedTo.map { _ in
            sourceOrderedSpanIndex ?? MarkdownSourceRangeIndex(sourceOrderedRanges: orderedSpans.map(\.sourceRange))
        }

        // On a partial render the caller only reads attributes inside
        // `restrictedTo`, so we only need to populate the base attributes there.
        // On a full render we populate the whole document.
        attributed.addAttributes(bodyTypingAttributes, range: restrictedTo ?? fullRange)

        let tablePlan = applyBlockStyles(to: attributed, document: document, visibilityPolicy: visibilityPolicy, source: document.source, width: width, imageBaseURL: imageBaseURL, restrictedTo: restrictedTo, sourceOrderedBlocks: orderedBlocks, sourceOrderedBlockIndex: blockIndex, mermaidImageProvider: mermaidImageProvider)
        applyInlineStyles(
            to: attributed,
            document: document,
            width: width,
            imageBaseURL: imageBaseURL,
            visibilityPolicy: visibilityPolicy,
            restrictedTo: restrictedTo,
            sourceOrderedSpans: orderedSpans,
            sourceOrderedSpanIndex: spanIndex
        )
        mergeNestedEmphasisTraits(
            to: attributed,
            document: document,
            visibilityPolicy: visibilityPolicy,
            precomputedSpans: nestedEmphasisSpans,
            sourceOrderedPrecomputedSpans: sourceOrderedNestedEmphasisSpans,
            restrictedTo: restrictedTo
        )
        restyleNestedLinks(
            to: attributed,
            document: document,
            visibilityPolicy: visibilityPolicy,
            precomputedSpans: nestedLinkSpans,
            sourceOrderedPrecomputedSpans: sourceOrderedNestedLinkSpans,
            restrictedTo: restrictedTo
        )
        renderLinkedImages(
            to: attributed,
            document: document,
            width: width,
            imageBaseURL: imageBaseURL,
            visibilityPolicy: visibilityPolicy,
            precomputed: linkedImageSpans,
            sourceOrderedPrecomputed: sourceOrderedLinkedImageSpans,
            restrictedTo: restrictedTo
        )
        applySpellCheckExclusions(
            to: attributed,
            document: document,
            restrictedTo: restrictedTo,
            sourceOrderedBlocks: orderedBlocks,
            sourceOrderedSpans: orderedSpans,
            sourceOrderedBlockIndex: blockIndex,
            sourceOrderedSpanIndex: spanIndex
        )
        // Concealed table rows must win against inline-span styling: cells
        // routinely contain emphasis/code spans, and `applyInlineStyles` would
        // otherwise repaint cell-internal characters with body font and the
        // accent foreground color — re-exposing the raw row text on top of
        // the grid attachment image. Re-applying row concealment last keeps
        // the rows invisible regardless of what inline markup they contain.
        reapplyConcealedTableRowOverrides(
            to: attributed,
            document: document,
            visibilityPolicy: visibilityPolicy,
            source: document.source,
            restrictedTo: restrictedTo,
            sourceOrderedBlocks: sourceOrderedBlocks,
            precomputedTablePlan: tablePlan
        )
        // After inline styling, so it wins over the multi-line inline-code span a
        // callout body's ``` … ``` otherwise parses as.
        styleAlertBodyFencedCode(
            to: attributed,
            document: document,
            visibilityPolicy: visibilityPolicy,
            restrictedTo: restrictedTo,
            sourceOrderedBlocks: sourceOrderedBlocks
        )
        // A code panel and an inline-code badge must never coexist: a quoted /
        // callout fence body is inline-parsed, so its ``` reads as inline code
        // and leaks a badge across the code panel (per-line pills -> stripes).
        stripInlineCodeInsideCodePanels(to: attributed, restrictedTo: restrictedTo)
        reapplyQuotedTableConcealment(to: attributed, document: document, width: width, visibilityPolicy: visibilityPolicy, restrictedTo: restrictedTo, sourceOrderedBlocks: sourceOrderedBlocks)
        if literalTableCaret != nil || activeRanges.contains(where: { $0.length > 0 }) {
            applyTableSourceSelectionPresentation(to: attributed, source: document.source, restrictedTo: restrictedTo)
        }

        if focusMode, !activeRanges.isEmpty {
            applyFocusModeDimming(
                to: attributed,
                activeRanges: activeRanges,
                source: document.source,
                restrictedTo: restrictedTo
            )
        }

        if activeLineHighlight {
            applyActiveLineHighlight(to: attributed, activeRanges: activeRanges, source: document.source)
        }

        return attributed
    }

    /// Source Code Mode rendering: the raw Markdown shown as syntax-tinted
    /// monospace text (see `renderSourceHighlighted`). The text stays byte-for-byte
    /// the document source; only color and font traits are layered over it.
    public func renderPlain(_ text: String, width: CGFloat) -> NSAttributedString {
        renderSourceHighlighted(text, width: width)
    }

    public var bodyTypingAttributes: [NSAttributedString.Key: Any] {
        return [
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize)),
            .foregroundColor: settings.palette.color(.text),
            .paragraphStyle: bodyParagraphStyle(paragraphSpacing: bodyParagraphSpacing)
        ]
    }

    public func styleSubtleSourceMarkup(in attributed: NSMutableAttributedString, range: NSRange?) {
        guard let range,
              range.location != NSNotFound,
              range.length > 0 else {
            return
        }

        attributed.addAttributes([
            .foregroundColor: settings.palette.color(.secondaryText).withAlphaComponent(0.72)
        ], range: range)
    }

}
