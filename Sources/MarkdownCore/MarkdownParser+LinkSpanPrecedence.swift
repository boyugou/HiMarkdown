import Foundation

extension MarkdownParser {
    /// Links bind tighter than emphasis (CommonMark: bracket structure is
    /// resolved before emphasis pairing): a `*`/`_`/`~`/`==`/`^` delimiter
    /// inside a link's text or destination is not a delimiter for prose
    /// outside it. The paired prose passes run independently of link parsing,
    /// so one of their spans can pair a delimiter inside a link with one
    /// outside — `*em [link*](url)` would conceal the literal `*` before the
    /// `](`. A span that contains the whole link (`*a [b](u) c*`) and one inside
    /// the link's text (`[a ~~b~~ c](u)`) are both legitimate and kept.
    ///
    /// An address is literal: the tildes of `https://a.b/~me~/` and the colons of
    /// `[a](x/:b:/c)` belong to it.
    ///
    /// - Parameter links: the links, images and wikilinks of `source`, in any order.
    func removingSpansCrossingLinks(
        _ spans: [MarkdownSpan], links: [MarkdownSpan], in source: NSString
    ) -> [MarkdownSpan] {
        guard !links.isEmpty, !spans.isEmpty else { return spans }
        let ordered = links.sorted { $0.sourceRange.location < $1.sourceRange.location }
        let index = MarkdownSourceRangeIndex(sourceOrderedRanges: ordered.map(\.sourceRange))
        return spans.filter { span in
            guard span.kind.isLiteralInAddresses else { return true }
            let range = span.sourceRange
            for link in ordered[index.candidateIndices(touching: range)]
                where NSIntersectionRange(range, link.sourceRange).length > 0 {
                if NSIntersectionRange(range, link.sourceRange) == link.sourceRange { continue }
                guard let label = Self.label(of: link, in: source),
                      NSIntersectionRange(range, label) == range else { return false }
                // `linkedImageSpans` pairs an image with the link that it fills.
                if range == label, case .image = span.kind { return false }
            }
            return true
        }
    }

    /// The part of a link that is read as Markdown. A bare address and a wikilink have none.
    private static func label(of link: MarkdownSpan, in source: NSString) -> NSRange? {
        switch link.kind {
        case .image: return link.contentRange
        case .link:
            let opening = link.openingMarkupRange
            return opening.length > 0 && source.character(at: opening.location) == 0x5B ? link.contentRange : nil
        default: return nil
        }
    }

    /// `<https://a.b>`, `https://a.b`, `www.a.b` and `me@a.b`, without those that
    /// are part of a link, an image or a wikilink.
    func autolinks(in source: String, outside links: [MarkdownSpan]) -> [MarkdownSpan] {
        var found = parseAutolinks(source)
        if syntaxOptions.autolinks {
            found += parseBareURLLinks(source) + parseWWWAutolinks(source)
        }
        let emails = syntaxOptions.autolinks ? parseBareEmailAutolinks(source) : []
        guard !found.isEmpty || !emails.isEmpty else { return [] }
        let taken = MarkdownRangeOverlapIndex(links.map(\.sourceRange))
        found.removeAll { taken.intersects($0.sourceRange) }
        guard !emails.isEmpty else { return found }
        let addresses = MarkdownRangeOverlapIndex((links + found).map(\.sourceRange))
        return found + emails.filter { !addresses.intersects($0.sourceRange) }
    }
}
