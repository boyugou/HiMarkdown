import MarkdownCore
import PlatformKit

/// What there is at the address of an image.
enum PictureLookup {
    case picture(PlatformImage)
    case missing(MissingPictureReason)
}

public extension MarkdownAttributeRenderer {
    /// Renders the badge pattern `[![alt](img)](href)`: an image that is the
    /// sole content of a wrapping link. `parseSpans` drops the inner image
    /// during containment dedup, so the standard inline pass never draws it and
    /// the link content shows literal `![alt](img)` text. This pass recovers the
    /// inner image (via `linkedImageSpans`) and paints it as a preview glyph,
    /// concealing both the image's own markup and the wrapping link's `[` /
    /// `](href)`.
    ///
    /// Concealment — and thus the image — applies only when the wrapping link is
    /// not focused; with the caret inside, the link reveals so its source can be
    /// edited, matching how a bare inline image reveals on focus. Clicking the
    /// glyph still opens `href`: the link span's `contentRange` covers the image,
    /// and `MarkdownLinkActivationResolver` re-derives that span at activation.
    func renderLinkedImages(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        width: CGFloat,
        imageBaseURL: URL?,
        visibilityPolicy: MarkupVisibilityPolicy,
        precomputed: [MarkdownParser.LinkedImage]? = nil,
        sourceOrderedPrecomputed: [MarkdownParser.LinkedImage]? = nil,
        restrictedTo: NSRange? = nil
    ) {
        let length = attributed.length
        let linkedImagesForRendering = sourceOrderedPrecomputed ?? MarkdownParser.sourceOrderedLinkedImages(
            precomputed ?? MarkdownParser(syntaxOptions: syntaxOptions)
                .linkedImageSpans(document.source, blocks: document.blocks)
        )
        for linked in linkedImagesForRendering {
            let linkRange = linked.link.sourceRange
            guard linkRange.location != NSNotFound, NSMaxRange(linkRange) <= length else { continue }
            if let restrictedTo {
                if linkRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(linkRange, restrictedTo) { continue }
            }
            let visibility = visibilityPolicy.visibility(for: linked.link, in: document.source)
            if visibility != .concealed {
                applyImageAttachmentIfAvailable(
                    to: attributed, span: linked.image, width: width, imageBaseURL: imageBaseURL, visibility: visibility
                )
                continue
            }

            // Conceal the wrapping link markup so only the image remains, then
            // paint the image over the inner image span. `applyImageAttachmentIfAvailable`
            // also collapses the inner image's own `![`…`](url)` markup.
            styleMarkup(in: attributed, range: linked.link.openingMarkupRange, visibility: .concealed)
            styleMarkup(in: attributed, range: linked.link.closingMarkupRange, visibility: .concealed)
            styleMarkup(in: attributed, range: linked.image.openingMarkupRange, visibility: .concealed)
            styleMarkup(in: attributed, range: linked.image.closingMarkupRange, visibility: .concealed)
            applyImageAttachmentIfAvailable(
                to: attributed,
                span: linked.image,
                width: width,
                imageBaseURL: imageBaseURL,
                visibility: .concealed
            )
        }
    }

    /// Shows the picture in place of its concealed source, or says why it is
    /// missing. Does nothing while the source is shown.
    func applyImageAttachmentIfAvailable(
        to attributed: NSMutableAttributedString,
        span: MarkdownSpan,
        width: CGFloat,
        imageBaseURL: URL?,
        visibility: MarkupVisibility
    ) {
        guard case let .image(altText, destination, title) = span.kind,
              let carrierLocation = imageCarrierLocation(for: span) else { return }
        // In a list item, a quote or a callout the text column is narrower.
        let line = attributed.attribute(.paragraphStyle, at: carrierLocation, effectiveRange: nil) as? NSParagraphStyle
        let width = width - (line?.headIndent ?? 0) + min(0, line?.tailIndent ?? 0)
        let carrierRange = (attributed.string as NSString).rangeOfComposedCharacterSequence(at: carrierLocation)
        guard let lookup = lookUpPicture(
            at: destination, imageBaseURL: imageBaseURL, loadsPreview: visibility == .concealed,
            onPermissionDenied: { folder in
                attributed.addAttribute(.hiMarkdownImageNeedsFolderAccess, value: folder, range: carrierRange)
            }
        ) else { return }

        let nsString = attributed.string as NSString
        let blockLine = blockImageLineRange(for: span, carrier: carrierLocation, in: nsString)
        let preview: MarkdownImagePreview
        switch lookup {
        case .picture(let image):
            preview = MarkdownImagePreview(
                image: image,
                bounds: fittedImageBounds(
                    for: image.size, availableWidth: width, requestedSize: MarkdownImageSize.parse(title: title)
                ),
                altText: altText
            )
        case .missing(let reason):
            let missing = missingPicture(
                reason, altText: altText, destination: destination, isLabel: blockLine == nil
            )
            guard blockLine != nil else {
                applyInlineImageGlyph(
                    to: attributed, sourceRange: span.sourceRange, artwork: .missingPicture(missing),
                    drawSize: missing.size(fitting: width), baselineOffset: -missing.labelDepth
                )
                return
            }
            let address = addressEnd(of: destination, after: span.closingMarkupRange, in: nsString)
            preview = MarkdownImagePreview(
                missing: missing, width: width,
                distanceToAddress: (address ?? NSMaxRange(span.sourceRange)) - carrierLocation
            )
        }
        // Kern reserves the image width independently of its glyph's font.
        // The paragraph reserves a block image's height, so its carrier can
        // keep the body font for the native insertion caret and input methods.
        let carrierFont = blockLine == nil
            ? PlatformFont.systemFont(ofSize: max(1, preview.bounds.height))
            : bodyFont(ofSize: CGFloat(settings.bodyFontSize))
        // The carrier may be a multi-UTF-16 grapheme — an emoji first character
        // of the alt text (an emoji alt as in `![<emoji>](x.png)`). Attach to the whole composed-character
        // sequence: a length-1 range would split the surrogate pair, styling half
        // the emoji as the carrier and collapsing the other half.
        let carrierChar = nsString.substring(with: carrierRange)
        let naturalCarrierWidth = (carrierChar as NSString).size(withAttributes: [.font: carrierFont]).width
        attributed.addAttributes([
            .hiMarkdownImagePreview: preview,
            .foregroundColor: PlatformColor.clear,
            .font: carrierFont,
            .kern: max(0, preview.bounds.width - naturalCarrierWidth)
        ], range: carrierRange)

        let concealStart = NSMaxRange(carrierRange)
        if span.contentRange.length > 0, concealStart < NSMaxRange(span.contentRange) {
            // Conceal the remaining alt text without splitting a composed
            // carrier. The block-image style below reserves one display row;
            // inline previews keep any wrapped hidden label lines negligible.
            let collapsed = NSMutableParagraphStyle()
            collapsed.lineBreakMode = .byCharWrapping
            collapsed.maximumLineHeight = 0.01
            collapsed.minimumLineHeight = 0.01
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: MarkdownAttributeRenderer.concealedMarkupFont,
                .paragraphStyle: collapsed
            ], range: NSRange(location: concealStart, length: NSMaxRange(span.contentRange) - concealStart))
        }

        // Reserve the image's height on its line for a BLOCK image (the sole
        // content of its line). The carrier font alone does not, because the body
        // paragraph style caps `maximumLineHeight` ~one text row tall, so the
        // taller image overflowed onto the lines below. A paragraph style is
        // per-line (taken from the line's first character), so set it across the
        // whole line; this also overrides the collapsed style applied to the
        // concealed source above (whose glyphs remain clear and tiny).
        // Scoped to block images so an inline image keeps the prose line height.
        guard let lineRange = blockLine else { return }
        let reserved = (attributed.attribute(
            .paragraphStyle,
            at: lineRange.location,
            effectiveRange: nil
        ) as? NSParagraphStyle)?
            .mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
        reserved.minimumLineHeight = preview.bounds.height
        reserved.maximumLineHeight = preview.bounds.height
        // A frozen image occupies one display row. Even near-zero-width data
        // URL source can wrap when long; clip its clear glyphs so it cannot add
        // extra rows with the image's reserved height.
        reserved.lineBreakMode = .byClipping
        attributed.addAttribute(.paragraphStyle, value: reserved, range: lineRange)
    }

    /// Where the address that follows `[alt]` ends. Nil for a reference, whose
    /// address is elsewhere.
    private func addressEnd(of destination: String, after closing: NSRange, in source: NSString) -> Int? {
        guard closing.location != NSNotFound, NSMaxRange(closing) <= source.length else { return nil }
        let address = source.range(of: destination, options: .literal, range: closing)
        if address.location != NSNotFound { return NSMaxRange(address) }
        let opening = source.range(of: "](", options: .literal, range: closing)
        return opening.location == NSNotFound ? nil : NSMaxRange(opening)
    }

    /// The character that carries the rendered preview: the alt text's first
    /// character, or the opening `!` for an empty alt (`![](path)`), which
    /// otherwise has no character left to attach the preview to and renders
    /// as nothing.
    private func imageCarrierLocation(for span: MarkdownSpan) -> Int? {
        if span.contentRange.length > 0 {
            return span.contentRange.location
        }
        let opening = span.openingMarkupRange
        if opening.location != NSNotFound, opening.length > 0 {
            return opening.location
        }
        return nil
    }

    /// Whether `span` is a sole-line block image with a drawable preview, and so
    /// should render as a frozen presentation (rendered + concealed regardless of
    /// the caret, with its line tagged so the caret steps out). A broken block
    /// image (no preview) returns false so its source stays revealable for fixing,
    /// and an inline image within prose returns false so it reveals on caret.
    func shouldFreezeBlockImage(_ span: MarkdownSpan, source: String, width: CGFloat, imageBaseURL: URL?) -> Bool {
        imageSpanIsSoleLineBlock(span, source: source)
            && blockImageHasPreview(span, width: width, imageBaseURL: imageBaseURL)
    }

    /// True when an image span is the sole (trimmed) content of its source line —
    /// a block image — as opposed to an inline image within prose. Block images
    /// render as a frozen, full-height preview; inline images reveal their source
    /// on caret. Mirrors the block-image height-reservation check in
    /// `applyImageAttachmentIfAvailable`.
    func imageSpanIsSoleLineBlock(_ span: MarkdownSpan, source: String) -> Bool {
        guard case .image = span.kind, let carrier = imageCarrierLocation(for: span) else { return false }
        return blockImageLineRange(for: span, carrier: carrier, in: source as NSString) != nil
    }

    private func blockImageLineRange(for span: MarkdownSpan, carrier: Int, in source: NSString) -> NSRange? {
        guard carrier < source.length, NSMaxRange(span.sourceRange) <= source.length else { return nil }
        let line = source.lineRange(for: NSRange(location: carrier, length: 0))
        guard line.location <= span.sourceRange.location,
              NSMaxRange(span.sourceRange) <= NSMaxRange(line) else { return nil }
        let prefix = NSRange(location: line.location, length: span.sourceRange.location - line.location)
        let suffix = NSRange(
            location: NSMaxRange(span.sourceRange),
            length: NSMaxRange(line) - NSMaxRange(span.sourceRange)
        )
        let content = CharacterSet.whitespacesAndNewlines.inverted
        guard source.rangeOfCharacter(from: content, range: prefix).location == NSNotFound,
              source.rangeOfCharacter(from: content, range: suffix).location == NSNotFound else { return nil }
        return line
    }

    /// Whether `span`'s image destination resolves to a drawable preview. Used to
    /// decide whether a block image freezes (a broken image keeps revealing its
    /// source so the URL can be fixed). The preview is memoized, so this does not
    /// re-decode when `applyImageAttachmentIfAvailable` fetches it again.
    func blockImageHasPreview(_ span: MarkdownSpan, width: CGFloat, imageBaseURL: URL?) -> Bool {
        guard case let .image(altText, destination, title) = span.kind else { return false }
        return imagePreview(
            destination: destination,
            width: width,
            imageBaseURL: imageBaseURL,
            requestedSize: MarkdownImageSize.parse(title: title),
            altText: altText
        ) != nil
    }

    /// Freezes a sole-line block image: tags its whole source line
    /// `.hiMarkdownFrozenBlockMarkup` so the text view's caret normalizer steps
    /// the caret past the image line (the source is edited through Source Code
    /// Mode) and a click never reveals it.
    func freezeBlockImageLine(in attributed: NSMutableAttributedString, span: MarkdownSpan, source: String) {
        guard let carrier = imageCarrierLocation(for: span) else { return }
        let ns = source as NSString
        guard carrier < ns.length else { return }
        let lineRange = ns.lineRange(for: NSRange(location: carrier, length: 0))
        guard lineRange.length > 0, NSMaxRange(lineRange) <= attributed.length else { return }
        attributed.addAttribute(.hiMarkdownFrozenBlockMarkup, value: true, range: lineRange)
    }

    /// Collapses the base64 payload of an inline image's `data:` URL to near-zero
    /// width in BOTH the concealed and revealed/source forms, so even with the
    /// caret inside the image the editor shows `…;base64,` without laying out the
    /// multi-KB token. Users add/delete whole image references but never
    /// hand-edit the payload, and a single huge unbreakable token is costly to
    /// lay out (char-wrapping restores linear layout; see
    /// `applyImageAttachmentIfAvailable`). Source bytes are untouched — only the
    /// payload's display font/width collapses.
    func collapseInlineDataURLPayload(in attributed: NSMutableAttributedString, span: MarkdownSpan, source: String) {
        guard case .image = span.kind else { return }
        let ns = source as NSString
        let range = span.sourceRange
        guard range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= ns.length else { return }

        let markerRange = ns.range(of: ";base64,", options: [.caseInsensitive], range: range)
        guard markerRange.location != NSNotFound else { return }

        let payloadStart = NSMaxRange(markerRange)
        let end = NSMaxRange(range)
        var index = payloadStart
        while index < end, Self.isBase64PayloadCharacter(ns.character(at: index)) {
            index += 1
        }
        let payloadLength = index - payloadStart
        // Only collapse a genuinely long payload; leave short data URLs legible.
        guard payloadLength > 24 else { return }

        let collapsed = NSMutableParagraphStyle()
        collapsed.lineBreakMode = .byCharWrapping
        attributed.addAttributes([
            .font: MarkdownAttributeRenderer.concealedMarkupFont,
            .foregroundColor: PlatformColor.clear,
            .paragraphStyle: collapsed
        ], range: NSRange(location: payloadStart, length: payloadLength))
    }

    private static func isBase64PayloadCharacter(_ c: unichar) -> Bool {
        (c >= 65 && c <= 90)   // A-Z
            || (c >= 97 && c <= 122) // a-z
            || (c >= 48 && c <= 57)  // 0-9
            || c == 43 || c == 47 || c == 61 // + / =
    }

    func imagePreview(
        destination: String,
        width: CGFloat,
        imageBaseURL: URL?,
        requestedSize: (width: CGFloat?, height: CGFloat?)? = nil,
        altText: String = "",
        loadsPreview: Bool = true,
        onPermissionDenied: ((URL) -> Void)? = nil
    ) -> MarkdownImagePreview? {
        guard case .picture(let image) = lookUpPicture(
            at: destination, imageBaseURL: imageBaseURL, loadsPreview: loadsPreview,
            onPermissionDenied: onPermissionDenied
        ) else { return nil }
        return MarkdownImagePreview(
            image: image,
            bounds: fittedImageBounds(for: image.size, availableWidth: width, requestedSize: requestedSize),
            altText: altText
        )
    }

    /// Nil while the source of the image is shown instead (`loadsPreview` is
    /// false). A missing permission is reported in that case too.
    internal func lookUpPicture(
        at destination: String, imageBaseURL: URL?, loadsPreview: Bool, onPermissionDenied: ((URL) -> Void)?
    ) -> PictureLookup? {
        // Inline base64 data URLs (`![alt](data:image/png;base64,…)`) render
        // directly from their decoded bytes. Beyond enabling the preview,
        // this is the load-bearing fix for cold-open performance on documents
        // that embed an image: the data URL is a single ~50 KB line, and
        // leaving it as plain text made TextKit lay out one enormous line
        // (~900 ms on a 77 KB doc). Rendering it as an image collapses the
        // source under a 1 pt attachment, so TextKit lays out one glyph.
        if destination.hasPrefix("data:") {
            guard loadsPreview else { return nil }
            return imageCache.dataURLImage(destination).map(PictureLookup.picture) ?? .missing(.notAPicture)
        }

        // `http`/`https` images are fetched asynchronously through the container-
        // supplied provider (a cache probe that kicks an off-main fetch on a
        // miss). The loader's completion callback re-renders once the bytes
        // arrive. The provider is absent when the `loadsRemoteImages` preference
        // is off.
        if let address = MarkdownImageURL.remote(from: destination) {
            guard loadsPreview else { return nil }
            guard let remoteImageProvider else { return .missing(.remotePicturesOff) }
            switch remoteImageProvider(destination) {
            case .image(let image): return .picture(image)
            case .loading: return .missing(.loading)
            case .failed: return .missing(.notLoaded(host: address.host() ?? destination))
            }
        }

        guard loadsPreview || localImageLoader != nil else { return nil }
        guard let imageURL = localImageURL(destination: destination, imageBaseURL: imageBaseURL) else {
            return loadsPreview ? .missing(problem(withPath: destination, imageBaseURL: imageBaseURL)) : nil
        }
        let result = localImageLoader?(imageURL, imageCache) ?? imageCache.load(at: imageURL)
        if case .permissionDenied = result { onPermissionDenied?(imageURL.deletingLastPathComponent()) }
        guard loadsPreview else { return nil }
        switch result {
        case .image(let image): return .picture(image)
        case .permissionDenied: return .missing(.needsFolderAccess)
        case .notFound: return .missing(.notFound(path: destination.removingPercentEncoding ?? destination))
        case .notAPicture: return .missing(.notAPicture)
        case .loading: return .missing(.loading)
        }
    }

    /// Why a path leads to no file at all.
    private func problem(withPath destination: String, imageBaseURL: URL?) -> MissingPictureReason {
        if destination.isEmpty { return .noAddress }
        let isRelative = URL(string: destination)?.scheme == nil
        return imageBaseURL == nil && isRelative
            ? .needsSavedDocument
            : .notFound(path: destination.removingPercentEncoding ?? destination)
    }

    func localImageURL(destination: String, imageBaseURL: URL?) -> URL? {
        MarkdownLocalImageResolver.resolve(
            destination: destination,
            imageBaseURL: imageBaseURL,
            rootURL: imageRootURL
        )
    }

    func fittedImageBounds(
        for imageSize: CGSize,
        availableWidth: CGFloat,
        requestedSize: (width: CGFloat?, height: CGFloat?)? = nil
    ) -> CGRect {
        // A picture is never enlarged. A wide one ends where the text, tables and code end.
        let maxWidth = max(96, availableWidth)
        // An explicit `=WxH` size wins (scaled to fit the column), preserving
        // the image's aspect ratio when only one dimension is given.
        if let requestedSize, requestedSize.width != nil || requestedSize.height != nil {
            let aspect = imageSize.height / max(1, imageSize.width)
            var targetWidth: CGFloat
            var targetHeight: CGFloat
            switch (requestedSize.width, requestedSize.height) {
            case let (w?, h?):
                targetWidth = w; targetHeight = h
            case let (w?, nil):
                targetWidth = w; targetHeight = w * aspect
            case let (nil, h?):
                targetHeight = h; targetWidth = h / max(0.01, aspect)
            default:
                targetWidth = imageSize.width; targetHeight = imageSize.height
            }
            // Never exceed the text column; scale both dimensions down together.
            if targetWidth > maxWidth {
                let scale = maxWidth / targetWidth
                targetWidth *= scale; targetHeight *= scale
            }
            return CGRect(x: 0, y: -4, width: targetWidth.rounded(), height: targetHeight.rounded())
        }
        let scale = min(1, maxWidth / imageSize.width)
        let fittedSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: 0, y: -4, width: fittedSize.width, height: fittedSize.height)
    }
}
