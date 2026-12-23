import CoreFoundation
import MarkdownCore
import PlatformKit

/// Pure geometry of a rendered table grid: column widths and row heights in the
/// image's native coordinate space (origin top-left, y increasing downward — the
/// grid image is built flipped), plus cell-rect and point-hit lookups.
///
/// Computed once from the styled cells and used both to draw the grid image
/// (`MarkdownTableImageRenderer`) and to position the in-place cell editor, so
/// the editable overlay always lines up with the drawn grid instead of being a
/// second, drift-prone measurement.
public struct MarkdownTableGridLayout {
    public let columnWidths: [CGFloat]
    public let rowHeights: [CGFloat]
    private let columnEnds: [CGFloat]
    private let rowEnds: [CGFloat]
    public let border: CGFloat
    public let cellPadX: CGFloat
    public let cellPadY: CGFloat
    /// The first column is at the right edge.
    public let startsAtRight: Bool

    public var columnCount: Int { columnWidths.count }
    public var rowCount: Int { rowHeights.count }
    public var totalWidth: CGFloat { (columnEnds.last ?? 0) + border }
    public var totalHeight: CGFloat { (rowEnds.last ?? 0) + border }

    public static let defaultCellPadX: CGFloat = 11
    private static let compactCellPadX: CGFloat = 6
    public static let defaultCellPadY: CGFloat = 8
    public static let defaultBorder: CGFloat = 1
    private static let rasterDimensionLimit: CGFloat = 5000

    /// Even an empty row occupies its top and bottom padding. Reject an
    /// impossible raster before parsing inline styles or measuring cell text.
    static func canFitRows(_ rowCount: Int) -> Bool {
        rowCount > 0 && CGFloat(rowCount) * (2 * defaultCellPadY) + defaultBorder < rasterDimensionLimit
    }

    var fitsRaster: Bool {
        totalWidth < Self.rasterDimensionLimit && totalHeight < Self.rasterDimensionLimit
    }

    /// Keep words whole when they fit; native layout breaks longer tokens as
    /// needed. The cell editor shares this mode with measurement and drawing.
    public static let cellLineBreakMode: NSLineBreakMode = .byWordWrapping

    /// Measures column widths and row heights from the styled display cells,
    /// fitting the grid to `targetWidth`: columns expand proportionally when the
    /// natural (single-line) width is narrower, and shrink — wrapping their cell
    /// text across multiple lines — when it is wider, so a wide table fits the
    /// editor column instead of being rasterized oversized and scaled down to
    /// unreadably small text. `rows[0]` is the header; the separator row must
    /// already be dropped (these are display rows, the same the image draws).
    /// Returns nil for an empty or degenerate table.
    public static func measure(rows: [[NSAttributedString]], targetWidth: CGFloat) -> MarkdownTableGridLayout? {
        measure(rows: rows, targetWidth: targetWidth, allowsTallGrid: false)
    }

    static func measure(
        rows: [[NSAttributedString]],
        targetWidth: CGFloat,
        allowsTallGrid: Bool,
        startsAtRight: Bool = false
    ) -> MarkdownTableGridLayout? {
        guard allowsTallGrid || canFitRows(rows.count), let header = rows.first, !header.isEmpty else { return nil }
        let columnCount = rows.map(\.count).max() ?? header.count
        guard CGFloat(columnCount) * (2 * defaultCellPadX) + defaultBorder < rasterDimensionLimit else { return nil }

        let cellPadY = defaultCellPadY
        let border = defaultBorder
        let blank = NSAttributedString(string: "")

        let measuredWidths = rows.map { $0.map { ceil($0.size().width) } }
        var naturalWidths = [CGFloat](repeating: 0, count: columnCount)
        for row in measuredWidths {
            for (column, width) in row.enumerated() {
                naturalWidths[column] = max(naturalWidths[column], width)
            }
        }

        let natural = naturalWidths.reduce(0, +) + CGFloat(columnCount) * 2 * defaultCellPadX
        let cellPadX: CGFloat
        let columnWidths: [CGFloat]
        if targetWidth > 0, targetWidth < natural {
            (columnWidths, cellPadX) = fittedColumns(
                rows: rows, measuredWidths: measuredWidths, naturalWidths: naturalWidths,
                naturalTotal: natural, target: targetWidth
            )
        } else {
            cellPadX = defaultCellPadX
            let scale = max(1, targetWidth / natural)
            columnWidths = naturalWidths.map { ($0 + 2 * cellPadX) * scale }
        }

        // Row heights against the final widths: a column shrunk below a cell's
        // natural width wraps that cell, so its row grows taller.
        var rowHeights = [CGFloat](repeating: 0, count: rows.count)
        for (r, row) in rows.enumerated() {
            for c in 0..<columnCount {
                let cell = c < row.count ? row[c] : blank
                let content = cellContentHeight(cell, width: columnWidths[c] - cellPadX * 2)
                rowHeights[r] = max(rowHeights[r], ceil(content) + cellPadY * 2)
            }
        }

        let layout = MarkdownTableGridLayout(
            columnWidths: columnWidths,
            rowHeights: rowHeights,
            columnEnds: cumulativeEnds(of: columnWidths),
            rowEnds: cumulativeEnds(of: rowHeights),
            border: border,
            cellPadX: cellPadX,
            cellPadY: cellPadY,
            startsAtRight: startsAtRight
        )
        guard layout.totalWidth > 0, layout.totalWidth < rasterDimensionLimit,
              layout.totalHeight > 0, layout.totalHeight.isFinite,
              allowsTallGrid || layout.fitsRaster else {
            return nil
        }
        return layout
    }

    /// Smallest content width a shrunk column keeps, so an over-budget table
    /// never collapses a column to a sliver. Columns whose natural content is
    /// already narrower than this keep their natural width.
    public static let minShrunkContentWidth: CGFloat = 32
    /// A longer word may break, so that one identifier or URL cannot take the
    /// room of the other columns. In ems, enough for "Temperature" in bold.
    private static let longestWholeWord: CGFloat = 7
    /// What a column gets for text that may break anywhere, in ems. Chinese
    /// would otherwise stand in lines of one character.
    private static let shortestLine: CGFloat = 4
    /// Before words break, a grid gets wider than its place and is drawn
    /// smaller as a whole, down to this scale and this size of its text.
    private static let smallestScale: CGFloat = 0.7
    private static let smallestTextSize: CGFloat = 11

    /// Columns for a grid whose single-line width exceeds `target`. The room
    /// goes, in this order, to whole words and numbers, to short values on one
    /// line, to longer tokens, and to prose.
    private static func fittedColumns(
        rows: [[NSAttributedString]], measuredWidths: [[CGFloat]], naturalWidths: [CGFloat],
        naturalTotal: CGFloat, target: CGFloat
    ) -> (widths: [CGFloat], padding: CGFloat) {
        let paddingCount = CGFloat(naturalWidths.count) * 2
        let compactPadding = paddingCount * compactCellPadX
        let minimums = naturalWidths.map { min($0, minShrunkContentWidth) }
        let textSize = textSize(of: rows)
        let longestWord = max(minShrunkContentWidth, longestWholeWord * textSize)
        let longestToken = max(longestWord, (target - compactPadding) / CGFloat(min(naturalWidths.count, 2)))
        let tokens = widestSegments(
            of: rows, measuredWidths: measuredWidths, minimums: minimums, limit: longestToken
        )
        let words = zip(tokens, naturalWidths).map {
            max(min($0, longestWord), min($1, shortestLine * textSize))
        }

        let wordsTotal = words.reduce(0, +) + compactPadding
        let scale = min(1, max(smallestScale, smallestTextSize / textSize))
        let width = min(max(target, wordsTotal), target / scale)
        guard width - compactPadding > minimums.reduce(0, +) else {
            // Retain usable columns when even the compact grid cannot fit.
            return (minimums.map { $0 + 2 * compactCellPadX }, compactCellPadX)
        }

        let shortValues = zip(words, naturalWidths).map { $1 <= longestWord ? $1 : $0 }
        let readable = zip(shortValues, tokens).map { max($0, $1) }
        let padding = max(compactCellPadX, min(
            defaultCellPadX * target / naturalTotal, (width - readable.reduce(0, +)) / paddingCount
        ))
        let budget = width - paddingCount * padding
        var contentWidths = minimums
        for wanted in [words, shortValues, readable] {
            contentWidths = raising(contentWidths, toward: wanted, budget: budget)
        }
        // Compact columns already at their natural width need no extra
        // room. Denser columns get a larger share of the remaining space.
        contentWidths = distributing(budget, from: contentWidths, toward: naturalWidths.map { min($0, budget) })
        return (contentWidths.map { $0 + 2 * padding }, padding)
    }

    private static func textSize(of rows: [[NSAttributedString]]) -> CGFloat {
        let cell = rows.lazy.joined().first { $0.length > 0 }
        return (cell?.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont)?.pointSize ?? 16
    }

    /// Raises every column to what it wants when the budget allows that.
    /// Otherwise those that want least get it, and the widest give way.
    private static func raising(_ lower: [CGFloat], toward upper: [CGFloat], budget: CGFloat) -> [CGFloat] {
        func widths(upTo cap: CGFloat) -> [CGFloat] { zip(lower, upper).map { max($0, min($1, cap)) } }
        var high = upper.max() ?? 0
        guard widths(upTo: high).reduce(0, +) > budget else { return widths(upTo: high) }
        var low: CGFloat = 0
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if widths(upTo: middle).reduce(0, +) > budget { high = middle } else { low = middle }
        }
        return widths(upTo: low)
    }

    private static func distributing(_ budget: CGFloat, from lower: [CGFloat], toward upper: [CGFloat]) -> [CGFloat] {
        let start = lower.reduce(0, +)
        let room = upper.reduce(0, +) - start
        guard room > 0 else { return lower }
        let fraction = min(1, max(0, (budget - start) / room))
        return zip(lower, upper).map { low, high in low + fraction * (high - low) }
    }

    /// The widest part of each column that a line break would split, up to `limit`.
    private static func widestSegments(
        of rows: [[NSAttributedString]], measuredWidths: [[CGFloat]], minimums: [CGFloat], limit: CGFloat
    ) -> [CGFloat] {
        var widths = minimums
        var measuredSegments: [NSAttributedString: CGFloat] = [:]
        var measuredCells = [Set<NSAttributedString>](repeating: [], count: minimums.count)
        for (rowIndex, row) in rows.enumerated() {
            for (column, cell) in row.enumerated() {
                let measured = measuredWidths[rowIndex][column]
                guard measured > widths[column], widths[column] < limit,
                      measuredCells[column].insert(cell).inserted else { continue }
                for segment in segments(of: cell.string) where widths[column] < limit {
                    let width: CGFloat
                    if segment.length == cell.length {
                        width = measured
                    } else {
                        let text = cell.attributedSubstring(from: segment)
                        width = measuredSegments[text] ?? ceil(text.size().width)
                        measuredSegments[text] = width
                    }
                    widths[column] = max(widths[column], min(measured, width, limit))
                }
            }
        }
        return widths
    }

    /// The parts of a text between its possible line breaks, without the spaces
    /// after them. These are line break boundaries, including CJK graphemes and
    /// hyphenated words. A number stays whole, so a date does not break at its hyphens.
    private static func segments(of source: String) -> [NSRange] {
        let text = source as NSString
        let tokenizer = CFStringTokenizerCreate(
            kCFAllocatorDefault, source as CFString, CFRange(location: 0, length: text.length),
            kCFStringTokenizerUnitLineBreak, nil
        )
        let nonWhitespace = CharacterSet.whitespacesAndNewlines.inverted
        var segments: [NSRange] = []
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let range = NSRange(location: token.location, length: token.length)
            let last = text.rangeOfCharacter(from: nonWhitespace, options: .backwards, range: range)
            guard last.location != NSNotFound else { continue }
            let segment = NSRange(location: range.location, length: NSMaxRange(last) - range.location)
            if let previous = segments.last, NSMaxRange(previous) == segment.location {
                let both = NSUnionRange(previous, segment)
                if isNumber(both, in: text) {
                    segments[segments.count - 1] = both
                    continue
                }
            }
            segments.append(segment)
        }
        return segments
    }

    private static func isNumber(_ range: NSRange, in text: NSString) -> Bool {
        text.rangeOfCharacter(from: .decimalDigits, options: [], range: range).location != NSNotFound
            && text.rangeOfCharacter(from: .letters, options: [], range: range).location == NSNotFound
    }

    /// Height the cell text occupies when laid out to `width`, wrapping as the
    /// draw pass does (`paragraphStyle(alignment:)`), so measured row heights
    /// match what `MarkdownTableImageRenderer` draws.
    public static func cellContentHeight(_ cell: NSAttributedString, width: CGFloat) -> CGFloat {
        guard cell.length > 0 else { return cell.size().height }
        let wrapped = wrappedCell(cell, alignment: .natural)
        return wrapped.boundingRect(
            with: CGSize(width: max(1, width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        ).height
    }

    /// Where the text of a column starts. Without an alignment of its own it follows the table.
    public func textAlignment(for alignment: MarkdownColumnAlignment) -> NSTextAlignment {
        switch alignment {
        case .none: return startsAtRight ? .right : .left
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }

    /// A copy of `cell` with the shared wrapping mode and given alignment. Its first letter decides
    /// the direction of its text.
    /// Prefer word boundaries for readable prose; native text layout still
    /// breaks overlong tokens and handles languages without spaces, keeping
    /// measurement and drawing within the same column width.
    public static func wrappedCell(_ cell: NSAttributedString, alignment: NSTextAlignment) -> NSAttributedString {
        let mutable = NSMutableAttributedString(attributedString: cell)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = cellLineBreakMode
        paragraph.alignment = alignment
        let isRightToLeft = MarkdownWritingDirection.ofTable([[cell.string]]) == .rightToLeft
        paragraph.baseWritingDirection = isRightToLeft ? .rightToLeft : .leftToRight
        mutable.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: mutable.length))
        return mutable
    }

    private static func cumulativeEnds(of sizes: [CGFloat]) -> [CGFloat] {
        var end: CGFloat = 0
        return sizes.map { size in
            end += size
            return end
        }
    }

    /// Rect of the display cell at (`row`, `column`) in native image coords, or
    /// nil if out of range. Matches the image draw loop, which starts each axis
    /// at `border / 2`.
    public func cellRect(row: Int, column: Int) -> CGRect? {
        guard row >= 0, row < rowCount, column >= 0, column < columnCount else { return nil }
        let start = border / 2 + (column == 0 ? 0 : columnEnds[column - 1])
        let x = startsAtRight ? totalWidth - start - columnWidths[column] : start
        let y = border / 2 + (row == 0 ? 0 : rowEnds[row - 1])
        return CGRect(x: x, y: y, width: columnWidths[column], height: rowHeights[row])
    }

    /// The display (row, column) containing `point` (native image coords), or
    /// nil when the point is outside the grid.
    public func cell(at point: CGPoint) -> (row: Int, column: Int)? {
        guard point.x >= 0, point.x < totalWidth, point.y >= 0, point.y < totalHeight else { return nil }
        let x = startsAtRight ? totalWidth - point.x : point.x
        return (band(at: point.y, ends: rowEnds), band(at: x, ends: columnEnds))
    }

    /// The draw rect can round each axis independently for TextKit. Map both
    /// edges using that actual rect so a tall grid's lower rows stay aligned.
    public func cellRect(row: Int, column: Int, in grid: CGRect) -> CGRect? {
        guard let cell = cellRect(row: row, column: column) else { return nil }
        let scaleX = grid.width / totalWidth
        let scaleY = grid.height / totalHeight
        return CGRect(
            x: grid.minX + cell.minX * scaleX,
            y: grid.minY + cell.minY * scaleY,
            width: cell.width * scaleX,
            height: cell.height * scaleY
        )
    }

    public func cell(at point: CGPoint, in grid: CGRect) -> (row: Int, column: Int)? {
        guard grid.contains(point), !grid.isEmpty else { return nil }
        let x = min(totalWidth.nextDown, (point.x - grid.minX) * totalWidth / grid.width)
        let y = min(totalHeight.nextDown, (point.y - grid.minY) * totalHeight / grid.height)
        return cell(at: CGPoint(x: x, y: y))
    }

    /// Rows that can paint into a visible slice, including lines on its edges.
    func rowsIntersecting(_ rect: CGRect) -> Range<Int> {
        guard rect.maxY > 0, rect.minY < totalHeight else { return 0..<0 }
        let first = band(at: max(0, rect.minY - border), ends: rowEnds)
        let last = band(at: min(totalHeight, rect.maxY + border), ends: rowEnds)
        return first..<(last + 1)
    }

    /// Shared dividers belong to the cell below or to the right. Both outer
    /// half-borders belong to their nearest cell.
    private func band(at position: CGFloat, ends: [CGFloat]) -> Int {
        let offset = position - border / 2
        var low = 0
        var high = ends.count
        while low < high {
            let middle = low + (high - low) / 2
            if offset < ends[middle] { high = middle } else { low = middle + 1 }
        }
        return min(low, ends.count - 1)
    }
}
