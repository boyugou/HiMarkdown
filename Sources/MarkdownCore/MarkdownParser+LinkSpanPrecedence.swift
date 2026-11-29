import Foundation

extension MarkdownParser {
    /// Links bind tighter than emphasis (CommonMark: bracket structure is
    /// resolved before emphasis pairing): a `*`/`_`/`~`/`==`/`^` delimiter
    /// inside a link's text or destination is not a delimiter for prose
    /// outside it. The paired prose passes run independently of link parsing,
    /// so one of their spans can pair a delimiter inside a link with one
    /// outside — `*em [link*](url)` would conceal the literal `*` before the
    /// `](`. Drop only spans that STRADDLE a link boundary: a span fully
    /// containing the link (`*a [b](u) c*`) and a span fully inside the
    /// link's text (`[a ~~b~~ c](u)`) are both legitimate and kept. Mirrors
    /// `removingSpansOverlappingCode` / `…MathSpans`, except those
    /// drop interior spans too (code/math content must stay unstyled) while
    /// link text styles its interior.
    func removingProseOverlappingLinkSpans(_ spans: [MarkdownSpan]) -> [MarkdownSpan] {
        removingSpansOverlapping(
            tighter: { kind in
                switch kind {
                case .link, .image, .wikilink: return true
                default: return false
                }
            },
            keepInterior: true,
            in: spans
        )
    }
}
