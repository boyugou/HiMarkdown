import MarkdownCore
import PlatformKit

/// Where a page draws what is not text: the bars of quotes, the panels of callouts and of code, and
/// horizontal rules. The rects follow the lines as they are laid out. Both editors draw from here.
public struct MarkdownPageDecorations {
    public struct Callout: Equatable {
        public let kind: MarkdownBlock.AlertKind
        public let panel: CGRect
        /// The part of the panel that has the full color.
        public let bar: CGRect
        public let isFaded: Bool
    }

    public struct Bar: Equatable {
        public let rect: CGRect
        public let isFaded: Bool
    }

    public struct Quotes: Equatable {
        public internal(set) var bars: [Bar] = []
        /// An outer callout comes before the callouts in it.
        public internal(set) var callouts: [Callout] = []

        public init() {}
    }

    public struct CodePanel {
        public let rect: CGRect
        public let style: MarkdownCodeBlockBackground
        /// Whether the code goes on below the range that was asked for.
        let isCut: Bool
    }

    private let layoutManager: NSLayoutManager
    private let container: NSTextContainer
    private let origin: CGPoint
    private let columnWidth: CGFloat
    private let text: NSTextStorage
    private let source: NSString
    private let metrics: MarkdownPageMetrics

    /// Nil without text or room. `origin` is where the view puts the text container.
    public init?(
        layoutManager: NSLayoutManager, container: NSTextContainer, origin: CGPoint, metrics: MarkdownPageMetrics
    ) {
        guard let text = layoutManager.textStorage, text.length > 0, container.size.width > 0 else { return nil }
        self.layoutManager = layoutManager
        self.container = container
        self.origin = origin
        self.text = text
        self.metrics = metrics
        source = text.string as NSString
        columnWidth = container.size.width
    }

    // MARK: - Lines

    /// How far beyond the visible part a shape goes that continues there. Its end stays out of sight.
    private static let overrun: CGFloat = 40

    /// The place of the text in a line, without the space above and below it.
    private func band(ofLineAt location: Int, allowsTrailingCaret: Bool = false) -> (top: CGFloat, bottom: CGFloat)? {
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        guard line.length > 0 else { return nil }
        let first = layoutManager.glyphIndexForCharacter(at: line.location)
        let last = layoutManager.glyphIndexForCharacter(at: NSMaxRange(line) - 1)
        guard last < layoutManager.numberOfGlyphs else { return nil }
        let style = text.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) as? NSParagraphStyle
        let top: CGRect
        let bottom: CGRect
        // A line that is as high as a drawing in it: its used rect is only as high as the caret.
        if let style, style.minimumLineHeight > 0 {
            top = MarkdownBlockMetrics.reservedBand(
                in: layoutManager.lineFragmentRect(forGlyphAt: first, effectiveRange: nil),
                style: style, allowsTrailingCaret: allowsTrailingCaret
            )
            bottom = top
        } else {
            top = layoutManager.lineFragmentUsedRect(forGlyphAt: first, effectiveRange: nil)
            // At the end of a file the writing line below a closed panel can
            // share the hidden delimiter's fragment. The caret is outside
            // both the code background and any enclosing quote.
            if NSMaxRange(line) == text.length, top.width == 0, top.height >= 1,
               text.attribute(.hiMarkdownCodeFenceEdge, at: line.location, effectiveRange: nil)
               as? MarkdownCodeFenceEdge == .closing {
                let y = layoutManager.lineFragmentRect(forGlyphAt: first, effectiveRange: nil).minY
                if y.isFinite, top.minY > y { return (y, y) }
            }
            bottom = first == last ? top : layoutManager.lineFragmentUsedRect(forGlyphAt: last, effectiveRange: nil)
        }
        guard top.minY.isFinite, bottom.maxY.isFinite else { return nil }
        return (top.minY, bottom.maxY)
    }

    private func spaceBelow(lineAt location: Int) -> CGFloat {
        (text.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacing ?? 0
    }

    private func rect(leading: CGFloat, width: CGFloat, top: CGFloat, bottom: CGFloat, mirrored: Bool) -> CGRect {
        CGRect(
            x: MarkdownBlockMetrics.leadingX(
                offset: leading, width: width, left: origin.x, right: origin.x + columnWidth, startsAtRight: mirrored
            ),
            y: origin.y + top, width: width, height: max(0, bottom - top)
        )
    }

    // MARK: - Rules

    /// The rule for the thematic break in `range`. It starts where the line would.
    public func rule(at range: NSRange) -> CGRect? {
        guard range.location < text.length, let band = band(ofLineAt: range.location, allowsTrailingCaret: true)
        else { return nil }
        let style = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
        let leading = style?.firstLineHeadIndent ?? 0
        let top = ((band.top + band.bottom - metrics.ruleWidth) / 2).rounded()
        return rect(
            leading: leading, width: max(0, columnWidth - leading), top: top, bottom: top + metrics.ruleWidth,
            mirrored: text.lineStartsAtRight(at: range.location)
        )
    }

    // MARK: - Code

    /// The panels of all code in `range`. The lines of one block follow each other without a gap
    /// in the attribute. That tells blocks apart even while their offsets are out of date.
    public func codePanels(in range: NSRange) -> [CodePanel] {
        let range = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        var groups: [(range: NSRange, style: MarkdownCodeBlockBackground)] = []
        text.enumerateAttribute(.hiMarkdownCodeBlock, in: range) { value, run, _ in
            guard let style = value as? MarkdownCodeBlockBackground else { return }
            if let last = groups.last, NSMaxRange(last.range) == run.location,
               last.style.isIndentedCode == style.isIndentedCode {
                groups[groups.count - 1].range.length += run.length
            } else {
                groups.append((run, style))
            }
        }
        return groups.compactMap { group in
            let last = NSMaxRange(group.range) - 1
            guard var top = band(ofLineAt: group.range.location)?.top,
                  var bottom = band(ofLineAt: last)?.bottom else { return nil }
            top -= continues(group.style, at: group.range.location - 1) ? Self.overrun : group.style.topPadding
            let isCut = continues(group.style, at: last + 1)
            bottom += isCut ? Self.overrun : group.style.bottomPadding
            let width = columnWidth - group.style.leadingInset - group.style.trailingInset
            return CodePanel(
                rect: rect(
                    leading: group.style.leadingInset, width: max(0, width), top: top, bottom: bottom, mirrored: false
                ),
                style: group.style, isCut: isCut
            )
        }
    }

    /// Where the name of the language stands in `panel`. Nil without a name or without room for it.
    public func languageLabel(in panel: CodePanel) -> CGRect? {
        MarkdownCodeLanguageLabelLayout.frame(
            for: panel.style.language, in: panel.rect, bodyFontSize: metrics.bodySize
        ).flatMap { freePlace(for: $0, in: panel) }
    }

    /// `frame` is in the corner behind the last line of code. If that line is so long that it gets
    /// there, the corner behind the first line is next, and nil if that one is taken too.
    public func freePlace(for frame: CGRect, in panel: CodePanel) -> CGRect? {
        // The last line is out of sight, and so is the corner.
        if panel.isCut { return frame }
        let atTop = frame.offsetBy(dx: 0, dy: panel.rect.minY + panel.rect.maxY - frame.minY - frame.maxY)
        return [frame, atTop].first(where: hasNoText)
    }

    /// Whether every line of text ends before `rect`, with a gap.
    private func hasNoText(in rect: CGRect) -> Bool {
        let area = rect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRectWithoutAdditionalLayout: area, in: container)
        var isFree = true
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, stop in
            guard used.minY < area.maxY, used.maxY > area.minY, used.maxX > area.minX - 8 else { return }
            isFree = false
            stop.pointee = true
        }
        return isFree
    }

    private func continues(_ style: MarkdownCodeBlockBackground, at location: Int) -> Bool {
        codeBackground(at: location)?.isIndentedCode == style.isIndentedCode
    }

    private func codeBackground(at location: Int) -> MarkdownCodeBlockBackground? {
        guard location >= 0, location < text.length else { return nil }
        return text.attribute(.hiMarkdownCodeBlock, at: location, effectiveRange: nil) as? MarkdownCodeBlockBackground
    }

    // MARK: - Quotes and callouts

    /// The bars and callouts that `visible` touches. `blocks` are in the order of the source.
    public func quotes(in blocks: [MarkdownBlock], touching visible: NSRange) -> Quotes {
        var quotes = Quotes()
        var lists = MarkdownListIndent.DepthResolver(source: source)
        var index = Self.firstIndex(in: blocks, endingAtOrAfter: visible.location)
        while index < blocks.count, blocks[index].sourceRange.location <= NSMaxRange(visible) {
            defer { index += 1 }
            var range = blocks[index].sourceRange
            var kind: MarkdownBlock.AlertKind?
            switch blocks[index].kind {
            case .alert(let alert):
                kind = alert
            case .quote:
                var first = index
                while first > 0, blocks[first - 1].kind == .quote { first -= 1 }
                while index + 1 < blocks.count, blocks[index + 1].kind == .quote { index += 1 }
                range = NSUnionRange(blocks[first].sourceRange, blocks[index].sourceRange)
            default:
                continue
            }
            guard NSMaxRange(range) <= text.length, range.length > 0 else { continue }
            appendQuote(
                range, kind: kind, isFaded: isFaded(range), visible: visible, lists: &lists, to: &quotes
            )
        }
        return quotes
    }

    /// The first block that reaches `location`. `blocks` are in the order of the source.
    public static func firstIndex(in blocks: [MarkdownBlock], endingAtOrAfter location: Int) -> Int {
        var low = 0
        var high = blocks.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(blocks[middle].sourceRange) < location { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// A piece of one bar, or a callout inside a quote.
    private struct Shape {
        let depth: Int
        var kind: MarkdownBlock.AlertKind?
        let start: Int
        var end: Int
        var isMirrored: Bool
        /// Whether it goes on below its last line, out of sight.
        var isCut = false
    }

    /// - Parameter kind: The kind of the callout that fills `range`, or nil for a quote.
    private func appendQuote(
        _ range: NSRange, kind: MarkdownBlock.AlertKind?, isFaded: Bool, visible: NSRange,
        lists: inout MarkdownListIndent.DepthResolver, to quotes: inout Quotes
    ) {
        let firstLine = source.lineRange(for: NSRange(location: range.location, length: 0)).location
        let lastLine = source.lineRange(for: NSRange(location: NSMaxRange(range) - 1, length: 0)).location
        if let kind, let top = band(ofLineAt: firstLine)?.top, let bottom = band(ofLineAt: lastLine)?.bottom {
            appendCallout(
                kind, leading: metrics.quoteTextIndent(ofLineAt: firstLine, depth: 0, source: source, lists: &lists),
                trailing: 0, top: top - calloutTop, bottom: bottom + spaceBelow(lineAt: lastLine),
                isMirrored: text.lineStartsAtRight(at: firstLine), isFaded: isFaded, to: &quotes
            )
        }

        // The shapes that reach the current line, one for each level, and the finished ones.
        var open: [Shape] = []
        var shapes: [Shape] = []
        // A callout draws the bar of its own level.
        let outermost = kind == nil ? 1 : 2
        let firstShapeLine = start(ofShapesAt: max(firstLine, min(visible.location, lastLine)), notBefore: firstLine)
        var line = firstShapeLine
        var isCut = false
        while line <= lastLine {
            let markers = MarkdownBlockquote.markerRun(atLineStart: line, in: source)
            // The text and its bar change in the same frame: both follow the rendered markers.
            let isRendered = markers.depth > 0
                && text.attribute(.hiMarkdownFrozenBlockMarkup, at: line, effectiveRange: nil) != nil
            let depth = isRendered ? markers.depth : outermost - 1
            func close(deeperThan depth: Int) {
                while let last = open.last, last.depth > depth { shapes.append(open.removeLast()) }
            }
            close(deeperThan: depth)
            // A callout is drawn as a whole, a bar as far as it can be seen.
            isCut = line > NSMaxRange(visible)
            if isCut, open.allSatisfy({ $0.kind == nil }) { break }
            let alert = open.contains { $0.kind != nil } ? nil : nestedAlert(at: line, markers: markers)
            if alert != nil { close(deeperThan: depth - 1) }

            // All lines of a quote start at the same side, except for code in it.
            let isMirrored = text.lineStartsAtRight(at: line)
            for index in open.indices {
                open[index].end = line
                open[index].isMirrored = open[index].isMirrored || isMirrored
            }
            var level = (open.last?.depth ?? outermost - 1) + 1
            while level <= depth {
                open.append(Shape(
                    depth: level, kind: level == depth ? alert : nil, start: line, end: line, isMirrored: isMirrored
                ))
                level += 1
            }
            let next = NSMaxRange(source.lineRange(for: NSRange(location: line, length: 0)))
            guard next > line else { break }
            line = next
        }
        let cutBars = isCut ? open.count : 0
        shapes.append(contentsOf: open)
        for index in shapes.indices.suffix(cutBars) { shapes[index].isCut = true }

        for shape in shapes.sorted(by: { ($0.depth, $0.start) < ($1.depth, $1.start) }) {
            guard var top = band(ofLineAt: shape.start)?.top, var bottom = band(ofLineAt: shape.end)?.bottom else {
                continue
            }
            let leading = metrics.quoteTextIndent(
                ofLineAt: shape.start, depth: shape.depth - 1, source: source, lists: &lists
            )
            // The space below the last line of a callout belongs to the callout.
            let outside = kind != nil && shape.end == lastLine ? calloutBottom : 0
            let below = max(0, spaceBelow(lineAt: shape.end) - outside)
            if let nested = shape.kind {
                appendCallout(
                    nested, leading: leading, trailing: kind == nil ? 0 : metrics.calloutTrailingPadding,
                    top: top - calloutTop, bottom: bottom + below, isMirrored: shape.isMirrored, isFaded: isFaded,
                    to: &quotes
                )
                continue
            }
            if shape.start == firstShapeLine, shape.start > firstLine {
                top -= Self.overrun
            } else if let code = codeBackground(at: shape.start) {
                top -= code.topPadding
            } else if nestedAlert(
                at: shape.start, markers: MarkdownBlockquote.markerRun(atLineStart: shape.start, in: source)
            ) != nil {
                top -= calloutTop
            } else {
                top += metrics.textRise
            }
            bottom += shape.isCut ? Self.overrun : below > 0 ? below : metrics.textRise
            let bar = rect(
                leading: leading, width: metrics.quoteBarWidth, top: top, bottom: bottom, mirrored: shape.isMirrored
            )
            quotes.bars.append(Bar(rect: bar, isFaded: isFaded))
        }
    }

    /// Focus mode leaves a quote as it is as long as one of its lines is in focus.
    private func isFaded(_ range: NSRange) -> Bool {
        var run = NSRange()
        let value = text.attribute(
            .hiMarkdownFaded, at: range.location, longestEffectiveRange: &run, in: range
        )
        return value != nil && run.length == range.length
    }

    private var calloutTop: CGFloat { metrics.calloutPadding - metrics.textRise }
    private var calloutBottom: CGFloat { metrics.calloutPadding + metrics.textRise }

    /// A nested callout is drawn as a whole. If `line` can belong to one, this is the first line of
    /// the nested quote around it.
    private func start(ofShapesAt line: Int, notBefore first: Int) -> Int {
        var start = source.lineRange(for: NSRange(location: line, length: 0)).location
        while start > first, MarkdownBlockquote.markerRun(atLineStart: start, in: source).depth > 1 {
            start = source.lineRange(for: NSRange(location: start - 1, length: 0)).location
        }
        return max(first, start)
    }

    private func nestedAlert(at line: Int, markers: MarkdownBlockquote.MarkerRun) -> MarkdownBlock.AlertKind? {
        let start = NSMaxRange(markers.range)
        guard markers.depth > 1, start < text.length, codeBackground(at: start) == nil else { return nil }
        let end = NSMaxRange(source.lineRange(for: NSRange(location: line, length: 0)))
        return MarkdownQuotedAlert.marker(
            in: NSRange(location: start, length: max(0, end - start)), source: source
        )?.kind
    }

    private func appendCallout(
        _ kind: MarkdownBlock.AlertKind, leading: CGFloat, trailing: CGFloat, top: CGFloat, bottom: CGFloat,
        isMirrored: Bool, isFaded: Bool, to quotes: inout Quotes
    ) {
        let width = max(0, columnWidth - leading - trailing)
        quotes.callouts.append(Callout(
            kind: kind,
            panel: rect(leading: leading, width: width, top: top, bottom: bottom, mirrored: isMirrored),
            bar: rect(
                leading: leading, width: metrics.quoteBarWidth, top: top, bottom: bottom, mirrored: isMirrored
            ),
            isFaded: isFaded
        ))
    }
}

private extension MarkdownCodeBlockBackground {
    var isIndentedCode: Bool { blockOriginID == Self.indentedCodeID }
}
