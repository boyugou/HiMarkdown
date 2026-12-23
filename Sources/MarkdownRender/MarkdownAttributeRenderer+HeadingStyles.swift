import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Applies a heading's font, color, and paragraph spacing to `block`, with
    /// two setext-specific corrections layered on top of the shared base style.
    ///
    /// A setext heading's markup is its underline (`===`/`---`), which sits BELOW
    /// the content (`markupRange.location >= NSMaxRange(contentRange)`), and its
    /// content can span several source lines. The base heading paragraph style is
    /// applied to the whole `block.sourceRange`, so:
    ///
    /// - The full trailing `paragraphSpacing` lands after EVERY source line of a
    ///   multi-line title, opening gaps between the title's own lines. Only the
    ///   last content line should keep the trailing gap; interior content lines
    ///   are zeroed to `paragraphSpacing == 0`.
    /// - The concealed underline line keeps full line geometry even though its
    ///   glyphs render clear at 0.01pt, leaving a visible blank band. The
    ///   underline line is collapsed (line height + spacing near zero) whenever
    ///   the heading's markup is concealed. When the caret is inside (the markup
    ///   reveals as editable source) the underline keeps the heading style.
    ///
    /// ATX headings have their markup at the line start (before the content) and
    /// a single content line, so neither correction fires — their styling is the
    /// base paragraph style over the whole range, unchanged.
    func applyHeadingParagraphSpacing(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        paragraphSpacingBefore: CGFloat,
        paragraphSpacing: CGFloat,
        weight: PlatformFont.Weight,
        level: Int,
        source: String,
        visibilityPolicy: MarkupVisibilityPolicy
    ) {
        if block.setextUnderlineRange == nil {
            attributed.addAttribute(
                .hiMarkdownATXHeadingHasTitle,
                value: !block.isEmptyHeading,
                range: block.sourceRange
            )
        }
        // An unfinished heading keeps its markers readable wherever the caret is. It has
        // its final size from the space on, so the first letter moves nothing.
        guard !block.isEmptyHeading else {
            let line = (source as NSString).substring(with: block.sourceRange)
            guard let next = line.drop(while: { $0 == " " }).drop(while: { $0 == "#" }).first,
                  next == " " || next == "\t" else { return }
            attributed.addAttributes([
                .font: bodyFont(ofSize: headingFontSize(forLevel: level), weight: weight),
                .foregroundColor: settings.palette.color(.secondaryText),
                .paragraphStyle: headingParagraphStyle(
                    paragraphSpacingBefore: paragraphSpacingBefore,
                    paragraphSpacing: paragraphSpacing
                )
            ], range: block.sourceRange)
            return
        }
        attributed.addAttributes([
            .font: bodyFont(ofSize: headingFontSize(forLevel: level), weight: weight),
            .foregroundColor: settings.palette.color(.heading),
            .paragraphStyle: headingParagraphStyle(
                paragraphSpacingBefore: paragraphSpacingBefore,
                paragraphSpacing: paragraphSpacing
            )
        ], range: block.sourceRange)
        styleFrozenBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)

        guard let underline = block.setextUnderlineRange else { return }

        let ns = source as NSString
        let full = NSRange(location: 0, length: ns.length)
        let lastContentLineStart = setextLastContentLineStart(block, in: ns)

        // Interior content lines of a multi-line title: zero the trailing gap so
        // the title's own lines sit together; keep the full gap on the last line.
        if lastContentLineStart > block.sourceRange.location {
            let interior = NSIntersectionRange(
                NSRange(
                    location: block.sourceRange.location,
                    length: lastContentLineStart - block.sourceRange.location
                ),
                full
            )
            if interior.length > 0 {
                attributed.addAttribute(
                    .paragraphStyle,
                    value: headingParagraphStyle(paragraphSpacingBefore: paragraphSpacingBefore, paragraphSpacing: 0),
                    range: interior
                )
            }
        }

        // The underline line collapses when its markup is concealed; the last
        // content line above it carries the heading's trailing gap, so the total
        // gap below the heading matches an ATX heading of the same level.
        guard visibilityPolicy.markupVisibility(for: block) == .concealed, underline.length > 0 else {
            return
        }
        let underlineLine = NSIntersectionRange(
            ns.lineRange(for: NSRange(location: underline.location, length: 0)),
            full
        )
        if underlineLine.length > 0 {
            attributed.addAttribute(.paragraphStyle, value: collapsedSetextUnderlineStyle(), range: underlineLine)
        }
    }

    /// A native edit can leave concealed heading attributes in text storage
    /// until the debounced render. Restyle on draft/title transitions so an
    /// empty heading cannot spend a frame with no visible insertion point.
    func needsImmediateATXHeadingRender(at editLocation: Int, in storage: NSAttributedString) -> Bool {
        guard storage.length > 0, (0...storage.length).contains(editLocation) else { return false }
        let left = max(0, editLocation - 1)
        let right = min(editLocation, storage.length - 1)
        let key = NSAttributedString.Key.hiMarkdownATXHeadingHasTitle
        guard storage.attribute(key, at: left, effectiveRange: nil) != nil
            || storage.attribute(key, at: right, effectiveRange: nil) != nil else { return false }

        let source = storage.string as NSString
        var start = 0
        var contentsEnd = 0
        source.getLineStart(
            &start,
            end: nil,
            contentsEnd: &contentsEnd,
            for: NSRange(location: editLocation, length: 0)
        )
        guard start < contentsEnd,
              let hadTitle = storage.attribute(key, at: start, effectiveRange: nil) as? Bool else { return false }
        let quote = MarkdownBlockquote.markerRun(atLineStart: start, in: source)
        var headingStart = NSMaxRange(quote.range)
        let text = NSRange(location: headingStart, length: max(0, contentsEnd - headingStart))
        if let item = MarkdownListMarkerGeometry(in: source, line: text), item.hasSeparatingWhitespace {
            headingStart = NSMaxRange(item.prefixRange)
        }
        guard headingStart < contentsEnd else { return true }
        let line = source.substring(with: NSRange(location: headingStart, length: contentsEnd - headingStart))
        let hasTitle = parser.parseATXHeadingLine(line).map { !$0.isEmptyHeading }
        return hasTitle != hadTitle
    }

    /// Start location of the last source line of a setext heading's content (the
    /// line that keeps the trailing paragraph gap). For empty content the content
    /// start is used.
    private func setextLastContentLineStart(_ block: MarkdownBlock, in ns: NSString) -> Int {
        let content = block.contentRange
        let probe = max(content.location, NSMaxRange(content) - 1)
        let clamped = min(max(0, probe), max(0, ns.length - 1))
        guard ns.length > 0 else { return block.sourceRange.location }
        return ns.lineRange(for: NSRange(location: clamped, length: 0)).location
    }

    private func collapsedSetextUnderlineStyle() -> NSParagraphStyle {
        let collapsed = NSMutableParagraphStyle()
        collapsed.minimumLineHeight = 0.01
        collapsed.maximumLineHeight = 0.01
        collapsed.lineSpacing = 0
        collapsed.paragraphSpacing = 0
        collapsed.paragraphSpacingBefore = 0
        return collapsed
    }
}
