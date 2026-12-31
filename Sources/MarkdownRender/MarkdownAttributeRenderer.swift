import MarkdownCore
import PlatformKit

public struct MarkdownAttributeRenderer {
    /// Font size applied to concealed markup characters. Small enough that even
    /// a long concealed run (a link's full target) collapses to imperceptible
    /// laid-out width, while staying nonzero so TextKit treats it as ordinary
    /// (if invisible) text rather than a zero-metrics edge case.
    public static let concealedMarkupFontSize: CGFloat = 0.01
    /// Shared because a long document uses it for every marker, and asking the
    /// system for a font each time is slow. A font never changes, so sharing it
    /// between threads is safe.
    nonisolated(unsafe) static let concealedMarkupFont = PlatformFont.systemFont(ofSize: concealedMarkupFontSize)

    private(set) var columnWidth: CGFloat = 0
    public let parser: MarkdownParser
    public let settings: EditorRenderSettings
    public let syntaxOptions: MarkdownSyntaxOptions
    public let imageCache: MarkdownImageCache
    public let tableGridImageCache: MarkdownTableGridImageCache
    public let inlineGlyphImageCache: MarkdownInlineGlyphImageCache
    /// Synchronous cache probe for an `http`/`https` image; see `MarkdownRemoteImageLoader`.
    /// Nil if the person does not want such images.
    public let remoteImageProvider: ((String) -> RemotePicture)?
    /// Hosts that have explicit folder access can hold it during a local read.
    public var localImageLoader: ((URL, MarkdownImageCache) -> MarkdownLocalImageLoadResult)?
    /// Says in the language of the app why a picture is missing.
    public var missingPictureText: (MissingPictureReason) -> String? = { _ in nil }
    /// Per-render image root from front matter. Nil keeps absolute filesystem paths.
    public var imageRootURL: URL?
    /// The commands the document defines for its formulas. Nil finds them with
    /// every render; see `updateMathDefinitions(for:)`.
    var mathDefinitions: MathDefinitions?
    /// The notes of the document. Nil finds them with every render that needs them.
    public var footnotes: MarkdownFootnotes?

    /// Whether edited math and diagrams reserve room for a preview beneath the source.
    public var drawsActiveMathBlockPreview = true

    public init(
        settings: EditorRenderSettings = .default,
        syntaxOptions: MarkdownSyntaxOptions = .default,
        imageCache: MarkdownImageCache = MarkdownImageCache(),
        tableGridImageCache: MarkdownTableGridImageCache = MarkdownTableGridImageCache(),
        inlineGlyphImageCache: MarkdownInlineGlyphImageCache = MarkdownInlineGlyphImageCache(),
        remoteImageProvider: ((String) -> RemotePicture)? = nil
    ) {
        self.settings = settings
        self.syntaxOptions = syntaxOptions
        self.imageCache = imageCache
        self.tableGridImageCache = tableGridImageCache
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
        return render(
            document: document,
            width: width,
            activeRanges: activeRanges,
            imageBaseURL: imageBaseURL,
            focusMode: focusMode,
            activeLineHighlight: activeLineHighlight
        )
    }

    public func parse(_ text: String) -> ParsedMarkdown {
        parser.parse(text)
    }

    /// - Parameter forTextStorage: The result goes into a text storage, which
    ///   gives each paragraph one style. Doing that here is much faster for a
    ///   long document.
    public func render(
        document: ParsedMarkdown,
        width: CGFloat,
        activeRanges: [NSRange] = [],
        imageBaseURL: URL? = nil,
        focusMode: Bool = false,
        focusRanges: [NSRange]? = nil,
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
        diagramProvider: ((String) -> DiagramPicture?)? = nil,
        literalTableCaret: Int? = nil,
        forTextStorage: Bool = false
    ) -> NSAttributedString {
        var pageRenderer = resolvingMathDefinitions(in: document)
        pageRenderer.columnWidth = width
        if restrictedTo == nil { pageRenderer.prepareFormulas(in: document) }
        // A partial render adds few runs, so only a full one needs the segments.
        let segmented = restrictedTo == nil && document.source.utf16.count > SegmentedAttributes.segmentLength
            ? SegmentedAttributes(document.source)
            : nil
        let attributed = segmented ?? NSMutableAttributedString(string: document.source)
        let fullRange = NSRange(location: 0, length: attributed.length)
        let activeRanges = sanitizedActiveRanges(activeRanges, sourceLength: fullRange.length)
        let visibilityPolicy = MarkupVisibilityPolicy(
            activeRanges: activeRanges,
            revealsSimpleBlockMarkupOnFocus: settings
                .revealsSimpleBlockMarkupOnFocus,
            literalTableCaret: literalTableCaret
        )
        let orderedBlocks = sourceOrderedBlocks ?? MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        let orderedSpans = sourceOrderedSpans ?? MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans)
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

        let tablePlan = pageRenderer.applyBlockStyles(
            to: attributed,
            document: document,
            visibilityPolicy: visibilityPolicy,
            source: document.source,
            width: width,
            imageBaseURL: imageBaseURL,
            restrictedTo: restrictedTo,
            sourceOrderedBlocks: orderedBlocks,
            sourceOrderedBlockIndex: blockIndex,
            diagramProvider: diagramProvider
        )
        pageRenderer.applyInlineStyles(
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
        pageRenderer.reapplyConcealedTableRowOverrides(
            to: attributed,
            document: document,
            visibilityPolicy: visibilityPolicy,
            source: document.source,
            restrictedTo: restrictedTo,
            sourceOrderedBlocks: sourceOrderedBlocks,
            precomputedTablePlan: tablePlan
        )
        pageRenderer.reapplyQuotedTableConcealment(
            to: attributed,
            document: document,
            width: width,
            visibilityPolicy: visibilityPolicy,
            restrictedTo: restrictedTo,
            sourceOrderedBlocks: sourceOrderedBlocks
        )
        if literalTableCaret != nil || activeRanges.contains(where: { $0.length > 0 }) {
            pageRenderer.applyTableSourceSelectionPresentation(
                to: attributed,
                source: document.source,
                restrictedTo: restrictedTo
            )
        }
        pageRenderer.layOutPage(
            attributed, document: document, blocks: orderedBlocks, blockIndex: blockIndex, width: width,
            activeRanges: activeRanges, restrictedTo: restrictedTo
        )

        pageRenderer.applyWritingDirections(
            to: attributed,
            orderedBlocks: orderedBlocks,
            blockIndex: blockIndex,
            source: document.source,
            restrictedTo: restrictedTo
        )

        if focusMode {
            let dimmingRanges = focusRanges
                .map { sanitizedActiveRanges($0, sourceLength: fullRange.length) } ?? activeRanges
            if !dimmingRanges.isEmpty {
                applyFocusModeDimming(
                    to: attributed,
                    activeRanges: dimmingRanges,
                    source: document.source,
                    restrictedTo: restrictedTo
                )
            }
        }

        if activeLineHighlight {
            applyActiveLineHighlight(to: attributed, activeRanges: activeRanges, source: document.source)
        }

        guard let segmented else { return attributed }
        if forTextStorage { segmented.unifyParagraphStyles() }
        return segmented.joined()
    }

    public var bodyTypingAttributes: [NSAttributedString.Key: Any] {
        paragraphTypingAttributes(gap: 0)
    }

    public func paragraphTypingAttributes(gap: CGFloat) -> [NSAttributedString.Key: Any] {
        let paragraph = bodyParagraphStyle()
        paragraph.paragraphSpacingBefore = gap
        return [
            .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize)),
            .foregroundColor: settings.palette.color(.text),
            .paragraphStyle: paragraph
        ]
    }

    public func styleSubtleSourceMarkup(in attributed: NSMutableAttributedString, range: NSRange?) {
        guard let range,
              range.location != NSNotFound,
              range.length > 0 else {
            return
        }

        attributed.addAttributes([
            .foregroundColor: settings.palette.color(.secondaryText)
        ], range: range)
    }
}
