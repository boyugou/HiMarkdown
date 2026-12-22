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

    private static func fittedColumns(
        rows: [[NSAttributedString]], measuredWidths: [[CGFloat]], naturalWidths: [CGFloat],
        naturalTotal: CGFloat, target: CGFloat
    ) -> (widths: [CGFloat], padding: CGFloat) {
        let paddingCount = CGFloat(naturalWidths.count) * 2
        let proportionalPadding = max(compactCellPadX, defaultCellPadX * target / naturalTotal)
        let minimums = naturalWidths.map { min($0, minShrunkContentWidth) }
        let compactBudget = target - paddingCount * compactCellPadX
        guard compactBudget > minimums.reduce(0, +) else {
            // Retain usable columns when even the compact grid cannot fit.
            return (minimums.map { $0 + 2 * compactCellPadX }, compactCellPadX)
        }

        // Reserve room for natural line-break segments, with a ceiling so a
        // single URL or identifier cannot set the minimum for a whole table.
        let largestSegment = max(minShrunkContentWidth, compactBudget / CGFloat(min(naturalWidths.count, 2)))
        var readableWidths = minimums
        var measuredSegments: [NSAttributedString: CGFloat] = [:]
        var measuredCells = [Set<NSAttributedString>](repeating: [], count: naturalWidths.count)
        for (rowIndex, row) in rows.enumerated() {
            for (column, cell) in row.enumerated() {
                let measured = measuredWidths[rowIndex][column]
                guard measured > readableWidths[column], readableWidths[column] < largestSegment,
                      measuredCells[column].insert(cell).inserted else { continue }
                readableWidths[column] = protectedSegmentWidth(
                    in: cell, measuredWidth: measured, minimum: readableWidths[column], limit: largestSegment,
                    measuredSegments: &measuredSegments
                )
            }
        }

        let readableTotal = readableWidths.reduce(0, +)
        let padding = max(compactCellPadX, min(proportionalPadding, (target - readableTotal) / paddingCount))
        let budget = target - paddingCount * padding
        let contentWidths: [CGFloat]
        if budget < readableTotal {
            // If the available width cannot preserve every segment, keep the
            // usable minimums and share the remaining width among them.
            contentWidths = distributing(budget, from: minimums, toward: readableWidths)
        } else {
            // Compact columns already at their natural width need no extra
            // room. Denser columns get a larger share of the remaining space.
            let usefulWidths = naturalWidths.map { min($0, budget) }
            contentWidths = distributing(budget, from: readableWidths, toward: usefulWidths)
        }
        return (contentWidths.map { $0 + 2 * padding }, padding)
    }

    private static func distributing(_ budget: CGFloat, from lower: [CGFloat], toward upper: [CGFloat]) -> [CGFloat] {
        let start = lower.reduce(0, +)
        let room = upper.reduce(0, +) - start
        guard room > 0 else { return lower }
        let fraction = min(1, max(0, (budget - start) / room))
        return zip(lower, upper).map { low, high in low + fraction * (high - low) }
    }

    private static func protectedSegmentWidth(
        in cell: NSAttributedString, measuredWidth: CGFloat, minimum: CGFloat, limit: CGFloat,
        measuredSegments: inout [NSAttributedString: CGFloat]
    ) -> CGFloat {
        let source = cell.string
        let text = source as NSString
        let length = text.length
        // Use line break boundaries, including CJK graphemes and hyphenated
        // words, rather than treating every run without spaces as indivisible.
        let tokenizer = CFStringTokenizerCreate(
            kCFAllocatorDefault, source as CFString, CFRange(location: 0, length: length),
            kCFStringTokenizerUnitLineBreak, nil
        )
        let nonWhitespace = CharacterSet.whitespacesAndNewlines.inverted
        var widest = minimum
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty, widest < limit {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let range = NSRange(location: token.location, length: token.length)
            let last = text.rangeOfCharacter(from: nonWhitespace, options: .backwards, range: range)
            guard last.location != NSNotFound else { continue }
            let content = NSRange(location: range.location, length: NSMaxRange(last) - range.location)
            let width: CGFloat
            if content.length == length {
                width = measuredWidth
            } else {
                let segment = cell.attributedSubstring(from: content)
                if let cached = measuredSegments[segment] {
                    width = cached
                } else {
                    width = ceil(segment.size().width)
                    measuredSegments[segment] = width
                }
            }
            // Taper protection above the limit so a small window resize
            // cannot suddenly reserve an entire long token's width.
            let protected = min(width, limit - (width - limit))
            widest = max(widest, min(measuredWidth, protected))
        }
        return widest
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
