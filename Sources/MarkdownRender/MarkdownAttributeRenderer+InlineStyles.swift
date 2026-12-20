import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    func applyInlineStyles(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        width: CGFloat,
        imageBaseURL: URL?,
        visibilityPolicy: MarkupVisibilityPolicy,
        restrictedTo: NSRange? = nil,
        sourceOrderedSpans: [MarkdownSpan]? = nil,
        sourceOrderedSpanIndex: MarkdownSourceRangeIndex? = nil
    ) {
        // Footnote definitions and equation numbers each require a full-document
        // scan but are only consumed by `.footnoteReference` spans and concealed
        // inline-math references. Defer both so a partial render over a range
        // containing neither pays nothing.
        var indexes = MarkdownInlineRenderIndexes(document: document)

        let spansForStyling = restrictedTo == nil
            ? document.spans
            : sourceOrderedSpans ?? MarkdownReparseWindowPlanner.sourceOrderedSpans(document.spans)
        let stylingIndices = restrictedTo.flatMap { sourceOrderedSpanIndex?.candidateIndices(touching: $0) }
            ?? spansForStyling.indices
        for index in stylingIndices {
            let span = spansForStyling[index]
            if let restrictedTo {
                if span.sourceRange.location > NSMaxRange(restrictedTo) { break }
                if !MarkdownRenderRange.intersects(span.sourceRange, restrictedTo) { continue }
            }
            var attributes: [NSAttributedString.Key: Any]
            var emphasisFamilyTraits: PlatformFontTraits?

            switch span.kind {
            // The emphasis family sets no foreground color: the base pass and
            // the block pass already colored the run (body text, a quote's
            // dimmed secondary, a completed task's strike color), and an
            // explicit full-strength text color here made bold words pop out
            // of dimmed contexts (`> some **bold** text`).
            case .strong:
                attributes = [:]
                emphasisFamilyTraits = .bold
            case .emphasis:
                attributes = [:]
                emphasisFamilyTraits = .italic
            case .strongEmphasis:
                attributes = [:]
                emphasisFamilyTraits = [.bold, .italic]
            case .code:
                // The rounded badge behind inline code is painted by the text
                // view (drawInlineCodeBackgrounds); a flat `.backgroundColor`
                // can't round or pad. The marker carries the content range.
                attributes = [
                    .font: codeFont(ofSize: CGFloat(settings.bodyFontSize - 1.5)),
                    .foregroundColor: settings.palette.color(.codeText),
                    .hiMarkdownInlineCode: true
                ]
            case .strikethrough:
                attributes = [
                    .foregroundColor: settings.palette.color(.secondaryText),
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue
                ]
            case .link(let destination, let title):
                attributes = [
                    .foregroundColor: settings.palette.color(.link),
                    .underlineStyle: NSUnderlineStyle.single.rawValue
                ]
                if let tooltip = linkTooltip(destination: destination, title: title) {
                    attributes[.hiMarkdownToolTip] = tooltip
                }
            case .image(_, let destination, let title):
                attributes = [
                    .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 1.5), weight: .medium),
                    .foregroundColor: settings.palette.color(.accent),
                    .backgroundColor: settings.palette.color(.codeBackground)
                ]
                if let tooltip = destinationTooltip(destination: destination, title: title) {
                    attributes[.hiMarkdownToolTip] = tooltip
                }
            case .hardLineBreak:
                attributes = [:]
            case .escape:
                attributes = [
                    .foregroundColor: settings.palette.color(.text)
                ]
            case .highlight:
                attributes = [
                    .backgroundColor: highlightBackgroundColor(),
                    .foregroundColor: settings.palette.color(.text)
                ]
            case .footnoteReference(let label):
                attributes = [
                    .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 3), weight: .regular),
                    .foregroundColor: settings.palette.color(.link),
                    .baselineOffset: 4
                ]
                if let body = indexes.footnoteDefinitions()[label], !body.isEmpty {
                    attributes[.hiMarkdownToolTip] = body
                }
            case .inlineMath:
                attributes = [
                    .font: codeFont(ofSize: CGFloat(settings.bodyFontSize - 1.5)),
                    .foregroundColor: settings.palette.color(.codeText)
                ]
            case .subscriptText:
                attributes = [
                    .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 3), weight: .regular),
                    .baselineOffset: -3
                ]
            case .superscriptText:
                attributes = [
                    .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 3), weight: .regular),
                    .baselineOffset: 4
                ]
            case .htmlUnderline:
                attributes = [
                    .underlineStyle: NSUnderlineStyle.single.rawValue
                ]
            case .ruby:
                // When concealed the furigana glyph is painted over the markup
                // by applyRubyAttachmentIfNeeded; when revealed the literal
                // `<ruby>…<rt>…</rt></ruby>` source shows in the body color.
                attributes = [
                    .foregroundColor: settings.palette.color(.text)
                ]
            case .htmlInlineTag(let tag):
                switch tag {
                case "kbd", "samp":
                    attributes = [
                        .font: codeFont(ofSize: CGFloat(settings.bodyFontSize - 1.5)),
                        .foregroundColor: settings.palette.color(.codeText),
                        .backgroundColor: settings.palette.color(.codeBackground)
                    ]
                case "mark":
                    attributes = [
                        .backgroundColor: highlightBackgroundColor(),
                        .foregroundColor: settings.palette.color(.text)
                    ]
                case "sub":
                    attributes = [
                        .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 3), weight: .regular),
                        .baselineOffset: -3
                    ]
                case "sup":
                    attributes = [
                        .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 3), weight: .regular),
                        .baselineOffset: 4
                    ]
                default:  // ins
                    attributes = [
                        .underlineStyle: NSUnderlineStyle.single.rawValue
                    ]
                }
            case .wikilink(let target, _):
                attributes = [
                    .foregroundColor: settings.palette.color(.link),
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .hiMarkdownToolTip: target
                ]
            case .hashtag(let name):
                attributes = [
                    .foregroundColor: settings.palette.color(.accent),
                    .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 1), weight: .medium),
                    .hiMarkdownToolTip: "#\(name)"
                ]
            case .emoji:
                // Body text color: when the emoji renders as a glyph attachment
                // this is moot, but if it falls back to the literal `:shortcode:`
                // text, body color reads as normal content, not dimmed/disabled.
                attributes = [
                    .foregroundColor: settings.palette.color(.text)
                ]
            }

            let styledRange = inlineAttributeRange(for: span)
            attributed.addAttributes(attributes, range: styledRange)
            if let emphasisFamilyTraits {
                applyEmphasisFamilyFont(to: attributed, range: styledRange, traits: emphasisFamilyTraits)
            }
            if case .code = span.kind {
                // The badge marker (above) sits on the content range so the rounded
                // background hugs the code, but the backticks must share the same
                // monospace font: when the caret reveals them they then match the
                // code's size and face instead of dropping to proportional body
                // text. Concealment still shrinks them to the hidden marker font.
                attributed.addAttribute(
                    .font,
                    value: codeFont(ofSize: CGFloat(settings.bodyFontSize - 1.5)),
                    range: span.sourceRange
                )
            }
            let visibility = visibilityPolicy.visibility(for: span, in: document.source)
            // A sole-line block image with a preview is frozen (see
            // `shouldFreezeBlockImage`): rendered and concealed regardless of the
            // caret, so a click can't collapse it to source and jolt the page.
            let blockImageFreeze = shouldFreezeBlockImage(
                span,
                source: document.source,
                width: width,
                imageBaseURL: imageBaseURL
            )
            let imageVisibility: MarkupVisibility = blockImageFreeze ? .concealed : visibility
            // Conceal/reveal the delimiter markup before installing any inline
            // image glyph. The glyph helpers reserve the rendered image's width
            // on the leading carrier character via `.kern` plus a body-font slot;
            // concealment otherwise shrinks that carrier to a 1pt font and the
            // reservation collapses, pulling following text under the image.
            styleMarkup(in: attributed, range: span.openingMarkupRange, visibility: imageVisibility)
            styleMarkup(in: attributed, range: span.closingMarkupRange, visibility: imageVisibility)
            // An aliased wikilink (`[[target|Alias]]`) displays only the alias:
            // the parser's contentRange is the alias, so the `target|` between
            // the opening brackets and the alias conceals with the markup and
            // reveals with it on focus — matching the HTML export, which links
            // the alias text to the target.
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
            let appliedImagePreview = applyImageAttachmentIfAvailable(
                to: attributed,
                span: span,
                width: width,
                imageBaseURL: imageBaseURL,
                visibility: imageVisibility
            )
            if blockImageFreeze {
                freezeBlockImageLine(in: attributed, span: span, source: document.source)
            }
            // An empty-alt image (`![](path)`) that got no preview has no
            // visible characters at all: the alt badge is empty and the whole
            // span (which is pure markup) was just concealed above. Restore a
            // visible badge over the literal source so the construct stays
            // discoverable and editable instead of rendering as a blank gap.
            // `styleMarkup(.revealed)` is not enough here — it only recolors,
            // while the conceal also shrank the font.
            if !appliedImagePreview, case .image = span.kind,
               span.contentRange.length == 0, visibility == .concealed {
                attributed.addAttributes([
                    .font: bodyFont(ofSize: CGFloat(settings.bodyFontSize - 1.5), weight: .medium),
                    .foregroundColor: settings.palette.color(.secondaryText)
                ], range: span.sourceRange)
            }
            // Keep a base64 data: payload collapsed even when revealed/in source
            // — users never hand-edit it, and the huge token is costly to lay out.
            collapseInlineDataURLPayload(in: attributed, span: span, source: document.source)
            applyEmojiAttachmentIfNeeded(to: attributed, span: span, visibility: visibility)
            applyRubyAttachmentIfNeeded(to: attributed, span: span, source: document.source, visibility: visibility)
            applyInlineMathAttachmentIfNeeded(
                to: attributed,
                span: span,
                source: document.source,
                visibility: visibility,
                equationNumbers: { indexes.equationNumbers() }
            )
        }
    }

    private func inlineAttributeRange(for span: MarkdownSpan) -> NSRange {
        switch span.kind {
        case .code:
            // The rounded inline-code badge should hug the rendered code text,
            // not the concealed backticks or normalized padding spaces. Keeping
            // the marker on the content range preserves the surrounding prose
            // spacing visually while source markup remains available through
            // MarkupVisibilityPolicy.
            return span.contentRange
        default:
            return span.sourceRange
        }
    }

    func linkTooltip(destination: String, title: String?) -> String? {
        destinationTooltip(destination: destination, title: title)
    }

    private func destinationTooltip(destination: String, title: String?) -> String? {
        if let title, !title.isEmpty {
            return title
        }

        return destination.isEmpty ? nil : destination
    }
}
