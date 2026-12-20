import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Merges traits for nested emphasis spans dropped by containment dedup.
    func mergeNestedEmphasisTraits(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        visibilityPolicy: MarkupVisibilityPolicy,
        precomputedSpans: [MarkdownSpan]? = nil,
        sourceOrderedPrecomputedSpans: [MarkdownSpan]? = nil,
        restrictedTo: NSRange? = nil
    ) {
        let spans = precomputedSpans ?? parser.nestedEmphasisSpans(document.source, blocks: document.blocks)
        let length = attributed.length
        let spansForMerging = restrictedTo == nil
            ? spans
            : sourceOrderedPrecomputedSpans ?? MarkdownReparseWindowPlanner.sourceOrderedSpans(spans)
        for span in spansForMerging {
            if let restrictedTo {
                if span.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(span.sourceRange, restrictedTo) { continue }
            }
            let range = span.contentRange
            guard range.location != NSNotFound, NSMaxRange(range) <= length else { continue }
            // A cross-line `~~…~~` reaches this pass only via the multi-line
            // emphasis scan (single-line strikethrough is styled by the primary
            // pass and excluded here). It owns the strike attribute and dimmed
            // color outright — there is no primary span over the same range to
            // conflict with.
            if span.kind == .strikethrough {
                attributed.addAttributes(
                    [
                        .foregroundColor: settings.palette.color(.secondaryText),
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue
                    ],
                    range: range
                )
                let visibility = visibilityPolicy.visibility(for: span)
                styleMarkup(in: attributed, range: span.openingMarkupRange, visibility: visibility)
                styleMarkup(in: attributed, range: span.closingMarkupRange, visibility: visibility)
                continue
            }
            let traits: PlatformFontTraits
            switch span.kind {
            case .strong: traits = .bold
            case .emphasis: traits = .italic
            case .strongEmphasis: traits = [.bold, .italic]
            default: continue
            }
            attributed.enumerateAttribute(.font, in: range, options: []) { value, subRange, _ in
                guard let existing = value as? PlatformFont else { return }
                let merged = existing.applying(traits)
                if merged != existing {
                    attributed.addAttribute(.font, value: merged, range: subRange)
                }
            }
            let visibility = visibilityPolicy.visibility(for: span)
            styleMarkup(in: attributed, range: span.openingMarkupRange, visibility: visibility)
            styleMarkup(in: attributed, range: span.closingMarkupRange, visibility: visibility)
        }
    }

    /// Restyles nested links/wikilinks/hashtags dropped by containment dedup.
    func restyleNestedLinks(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        visibilityPolicy: MarkupVisibilityPolicy,
        precomputedSpans: [MarkdownSpan]? = nil,
        sourceOrderedPrecomputedSpans: [MarkdownSpan]? = nil,
        restrictedTo: NSRange? = nil
    ) {
        let length = attributed.length
        let links = precomputedSpans ?? parser.nestedLinkSpans(document.source, blocks: document.blocks)
        let linksForStyling = restrictedTo == nil
            ? links
            : sourceOrderedPrecomputedSpans ?? MarkdownReparseWindowPlanner.sourceOrderedSpans(links)
        for span in linksForStyling {
            guard span.sourceRange.location != NSNotFound, NSMaxRange(span.sourceRange) <= length else { continue }
            if let restrictedTo {
                if span.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(span.sourceRange, restrictedTo) { continue }
            }
            var attributes: [NSAttributedString.Key: Any]
            switch span.kind {
            case .link(let destination, let title):
                attributes = [
                    .foregroundColor: settings.palette.color(.link),
                    .underlineStyle: NSUnderlineStyle.single.rawValue
                ]
                if let tooltip = linkTooltip(destination: destination, title: title) {
                    attributes[.hiMarkdownToolTip] = tooltip
                }
            case .wikilink(let target, _):
                attributes = [
                    .foregroundColor: settings.palette.color(.link),
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .hiMarkdownToolTip: target
                ]
            case .hashtag(let name):
                attributes = [.foregroundColor: settings.palette.color(.accent), .hiMarkdownToolTip: "#\(name)"]
            default:
                continue
            }
            attributed.addAttributes(attributes, range: span.contentRange)
            let visibility = visibilityPolicy.visibility(for: span)
            styleMarkup(in: attributed, range: span.openingMarkupRange, visibility: visibility)
            styleMarkup(in: attributed, range: span.closingMarkupRange, visibility: visibility)
            // An aliased wikilink (`[[target|Alias]]`) shows only the alias:
            // conceal the `target|` prefix between `[[` and the alias, matching
            // the primary inline pass and the HTML export. Without this a
            // wikilink nested inside a larger span (`**[[Page|Label]]**`) — styled
            // only by this recovery pass — leaks "Page|Label".
            if case .wikilink = span.kind, visibility == .concealed {
                let prefixStart = NSMaxRange(span.openingMarkupRange)
                let prefixLength = span.contentRange.location - prefixStart
                if prefixLength > 0 {
                    styleMarkup(
                        in: attributed,
                        range: NSRange(location: prefixStart, length: prefixLength),
                        visibility: .concealed
                    )
                }
            }
        }
    }
}
