import Foundation

extension MarkdownParser {
    /// An image that is the entire clickable content of a wrapping link
    /// (`[![alt](img)](href)`, the badge pattern). `image` is the inner image
    /// span; `href` is the outer link's destination. The image is rendered as a
    /// glyph over the link's content so the badge shows the picture rather than
    /// literal `![alt](img)` text. Activation is unaffected: the wrapping link
    /// span's `contentRange` already covers the image, so a Command-click on the
    /// glyph resolves and opens `href` through the existing link-activation path.
    public struct LinkedImage: Equatable, Sendable {
        public let image: MarkdownSpan
        public let link: MarkdownSpan
        public let href: String

        public init(image: MarkdownSpan, link: MarkdownSpan, href: String) {
            self.image = image
            self.link = link
            self.href = href
        }
    }

    public static func sourceOrderedLinkedImages(_ linkedImages: [LinkedImage]) -> [LinkedImage] {
        guard linkedImages.count > 1 else {
            return linkedImages
        }

        for index in linkedImages.indices.dropFirst() {
            if !isOrdered(linkedImages[index - 1].link.sourceRange, beforeOrAt: linkedImages[index].link.sourceRange) {
                return linkedImages.sorted { lhs, rhs in
                    isOrdered(lhs.link.sourceRange, before: rhs.link.sourceRange)
                }
            }
        }

        return linkedImages
    }

    private static func isOrdered(_ lhs: NSRange, beforeOrAt rhs: NSRange) -> Bool {
        if lhs.location == rhs.location {
            return lhs.length >= rhs.length
        }
        return lhs.location < rhs.location
    }

    private static func isOrdered(_ lhs: NSRange, before rhs: NSRange) -> Bool {
        if lhs.location == rhs.location {
            return lhs.length > rhs.length
        }
        return lhs.location < rhs.location
    }

    /// Image spans that form the sole content of a wrapping link, paired with the
    /// link's destination. `parseSpans` drops the inner image during containment
    /// dedup (the link is the strictly larger span), which is why this is
    /// recovered here from undeduped passes — the same recovery strategy
    /// `nestedLinkSpans` uses for link-in-emphasis.
    ///
    /// A link qualifies only when its content is exactly one image and nothing
    /// else (the image's `sourceRange` equals the link's `contentRange`), so
    /// `[text ![x](i)](u)` — mixed content — is left as an ordinary link.
    /// Excluded code/math/etc. ranges are filtered out, and the lookup keys
    /// images by their start location for an O(n) pairing rather than a nested
    /// scan.
    /// Whether `source` holds the literal badge opener `[![`, within `range` when given.
    /// A `NSString` literal search: `String.contains` is an order of magnitude slower
    /// on a large document and this runs on every keystroke.
    public static func containsLinkedImageOpener(in source: String, range: NSRange? = nil) -> Bool {
        let ns = source as NSString
        let full = NSRange(location: 0, length: ns.length)
        let searchRange = range.map { NSIntersectionRange($0, full) } ?? full
        guard searchRange.length >= 3 else { return false }
        return ns.range(of: "[![", options: .literal, range: searchRange).location != NSNotFound
    }

    public func linkedImageSpans(_ source: String, blocks: [MarkdownBlock]) -> [LinkedImage] {
        // A badge is a link whose content is exactly one image, so the link's `[`
        // is immediately followed by the image's `![` — the literal substring
        // `[![` must appear. Gating on it (rather than on any `[`) skips the six
        // full-document span scans below for the overwhelmingly common document
        // that has ordinary links but no badge, which matters because this runs
        // unspliced over the whole source on every render.
        guard Self.containsLinkedImageOpener(in: source) else {
            return []
        }
        let excludedRanges = blocks.compactMap { block -> NSRange? in
            switch block.kind {
            case .fencedCodeBlock, .mathBlock, .indentedCodeBlock, .frontMatter,
                 .htmlComment, .tableSeparatorRow, .tableOfContents:
                return block.sourceRange
            default:
                return nil
            }
        }
        let excludedIndex = MarkdownRangeOverlapIndex(excludedRanges)

        let referenceDefinitions = parseReferenceDefinitions(source, blocks: blocks)
        var images = parseImages(source)
        images.append(contentsOf: parseReferenceImages(
            source,
            definitions: referenceDefinitions.destinationsByLabel,
            titles: referenceDefinitions.titlesByLabel
        ))
        guard !images.isEmpty else { return [] }

        var imagesByLocation: [Int: MarkdownSpan] = [:]
        for image in images where !excludedIndex.intersects(image.sourceRange) {
            // On the rare collision of two images at one start, keep the longer.
            if let existing = imagesByLocation[image.sourceRange.location],
               existing.sourceRange.length >= image.sourceRange.length {
                continue
            }
            imagesByLocation[image.sourceRange.location] = image
        }

        var links = parseLinks(source)
        links.append(contentsOf: parseReferenceLinks(
            source,
            definitions: referenceDefinitions.destinationsByLabel,
            titles: referenceDefinitions.titlesByLabel
        ))

        // Inline code binds tighter than the link / image syntax (CommonMark),
        // but the block `excludedRanges` above only cover fenced/indented code. A
        // wrapping link whose delimiters fall inside an INLINE `` `…` `` must not
        // be promoted to a badge — otherwise a verbatim `` `[![alt](i)](u)` ``
        // paints the image glyph instead of showing the literal source, exactly
        // the gap `nestedLinkSpans` closes for ordinary nested links. A link that
        // fully contains a code span (the code lives inside its content) is kept.
        let codeRanges = parseCodeSpans(
            source,
            structuralExclusions: Self.structuralCodeExclusions(in: blocks),
            blockBoundaries: blocks.map(\.sourceRange)
        ).compactMap { span -> NSRange? in
            if case .code = span.kind { return span.sourceRange }
            return nil
        }
        let codeIndex = codeRanges.isEmpty ? nil : MarkdownRangeOverlapIndex(codeRanges)

        var result: [LinkedImage] = []
        for link in links {
            guard case let .link(destination, _) = link.kind,
                  !excludedIndex.intersects(link.sourceRange),
                  !linkOverlapsCodeWithoutContaining(link.sourceRange, codeRanges: codeRanges, codeIndex: codeIndex),
                  let image = imagesByLocation[link.contentRange.location],
                  NSEqualRanges(image.sourceRange, link.contentRange) else {
                continue
            }
            result.append(LinkedImage(image: image, link: link, href: destination))
        }
        return result
    }

    /// True when `linkRange` intersects any inline code span without fully
    /// containing it, in which case the code span wins and the badge is dropped.
    private func linkOverlapsCodeWithoutContaining(
        _ linkRange: NSRange,
        codeRanges: [NSRange],
        codeIndex: MarkdownRangeOverlapIndex?
    ) -> Bool {
        guard let codeIndex, codeIndex.intersects(linkRange) else { return false }
        let linkEnd = NSMaxRange(linkRange)
        for code in codeRanges where NSIntersectionRange(linkRange, code).length > 0 {
            let fullyContainsCode = linkRange.location <= code.location && linkEnd >= NSMaxRange(code)
            if !fullyContainsCode { return true }
        }
        return false
    }
}
