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
        let length = attributed.length
        let spansForMerging = sourceOrderedPrecomputedSpans ?? MarkdownReparseWindowPlanner.sourceOrderedSpans(
            precomputedSpans ?? parser.nestedEmphasisSpans(document.source, blocks: document.blocks)
        )
        for span in spansForMerging {
            if let restrictedTo {
                if span.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(span.sourceRange, restrictedTo) { continue }
            }
            let range = span.contentRange
            guard range.location != NSNotFound, NSMaxRange(range) <= length else { continue }
            let visibility = visibilityPolicy.visibility(for: span)
            #if canImport(AppKit)
            rememberEnclosingStyle(of: span, in: attributed, policy: visibilityPolicy)
            #endif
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
            attributed.enumerateAttributes(in: range, options: []) { attributes, subRange, _ in
                #if canImport(AppKit)
                // A code span inside an emphasized link was styled before
                // the surrounding bold or italic words were recovered.
                if var prose = attributes[.proseAfterInline] as? [NSAttributedString.Key: Any],
                   let font = prose[.font] as? PlatformFont {
                    prose[.font] = font.applying(traits)
                    attributed.addAttribute(.proseAfterInline, value: prose, range: subRange)
                }
                #endif
                guard let existing = attributes[.font] as? PlatformFont, !Self.isHidden(attributes) else { return }
                let merged = existing.applying(traits)
                if merged != existing {
                    attributed.addAttribute(.font, value: merged, range: subRange)
                }
            }
            if traits.contains(.italic) { SyntheticItalic.apply(to: attributed, range: range) }
            styleMarkup(in: attributed, range: span.openingMarkupRange, visibility: visibility)
            styleMarkup(in: attributed, range: span.closingMarkupRange, visibility: visibility)
        }
    }

    /// Concealed markup, and the characters that a picture, a formula or an emoji is drawn over.
    private static func isHidden(_ attributes: [NSAttributedString.Key: Any]) -> Bool {
        (attributes[.foregroundColor] as? PlatformColor) == .clear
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
        let linksForStyling = sourceOrderedPrecomputedSpans ?? MarkdownReparseWindowPlanner.sourceOrderedSpans(
            precomputedSpans ?? parser.nestedLinkSpans(document.source, blocks: document.blocks)
        )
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
            attributed.enumerateAttributes(in: span.contentRange, options: []) { existing, shown, _ in
                #if canImport(AppKit)
                if var prose = existing[.proseAfterInline] as? [NSAttributedString.Key: Any] {
                    prose[.foregroundColor] = attributes[.foregroundColor]
                    attributed.addAttribute(.proseAfterInline, value: prose, range: shown)
                }
                #endif
                guard !Self.isHidden(existing) else { return }
                attributed.addAttributes(attributes, range: shown)
            }
            let visibility = visibilityPolicy.visibility(for: span, in: document.source)
            #if canImport(AppKit)
            rememberEnclosingStyle(of: span, in: attributed, policy: visibilityPolicy)
            #endif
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
