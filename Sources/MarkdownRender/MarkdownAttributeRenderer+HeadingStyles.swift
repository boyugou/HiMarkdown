import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Gives a heading its font and color.
    ///
    /// The underline of a setext heading is a line of its own below the title, and it keeps its
    /// height although its characters are hidden. So the line is collapsed as well, unless the
    /// person has chosen to see the markup of the line with the caret.
    internal func applyHeadingStyle(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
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
        guard block.hasHeadingSize(in: source as NSString) else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = headingLineHeightMultiple
        attributed.addAttributes([
            .font: bodyFont(ofSize: headingFontSize(forLevel: level), weight: headingWeight(forLevel: level)),
            // An unfinished heading keeps its markers readable wherever the caret is.
            .foregroundColor: settings.palette.color(block.isEmptyHeading ? .secondaryText : .heading),
            .paragraphStyle: paragraph
        ], range: block.sourceRange)
        guard !block.isEmptyHeading else { return }
        styleFrozenBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)

        guard let underline = block.setextUnderlineRange, underline.length > 0,
              visibilityPolicy.markupVisibility(for: block) == .concealed else { return }
        let ns = source as NSString
        attributed.addAttribute(
            .paragraphStyle,
            value: collapsedSetextUnderlineStyle(),
            range: ns.lineRange(for: NSRange(location: underline.location, length: 0))
        )
    }

    internal func headingWeight(forLevel level: Int) -> PlatformFont.Weight {
        level <= 2 ? .bold : .semibold
    }

    /// Large letters need less space between their lines than small ones.
    internal var headingLineHeightMultiple: CGFloat { 1 + 0.4 * CGFloat(settings.lineHeightMultiple - 1) }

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

extension MarkdownBlock {
    /// Whether a heading has the size of its level. An unfinished one has it from the space behind
    /// its markers on, so the first letter moves nothing.
    func hasHeadingSize(in source: NSString) -> Bool {
        guard isEmptyHeading else { return true }
        let line = source.substring(with: sourceRange)
        return [" ", "\t"].contains(line.drop { $0 == " " }.drop { $0 == "#" }.first)
    }
}
