import PlatformKit
import MarkdownCore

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
    public let border: CGFloat
    public let cellPadX: CGFloat
    public let cellPadY: CGFloat

    public var columnCount: Int { columnWidths.count }
    public var rowCount: Int { rowHeights.count }
    public var totalWidth: CGFloat { columnWidths.reduce(0, +) + border }
    public var totalHeight: CGFloat { rowHeights.reduce(0, +) + border }

    public static let defaultCellPadX: CGFloat = 11
    public static let defaultCellPadY: CGFloat = 8
    public static let defaultBorder: CGFloat = 1
    private static let rasterDimensionLimit: CGFloat = 5000

    /// Even an empty row occupies its top and bottom padding. Reject an
    /// impossible raster before parsing inline styles or measuring cell text.
    static func canFitRows(_ rowCount: Int) -> Bool {
        rowCount > 0 && CGFloat(rowCount) * (2 * defaultCellPadY) + defaultBorder < rasterDimensionLimit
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
        guard canFitRows(rows.count), let header = rows.first, !header.isEmpty else { return nil }
        let columnCount = rows.map(\.count).max() ?? header.count
        guard CGFloat(columnCount) * (2 * defaultCellPadX) + defaultBorder < rasterDimensionLimit else { return nil }

        let cellPadX = defaultCellPadX
        let cellPadY = defaultCellPadY
        let border = defaultBorder
        let blank = NSAttributedString(string: "")

        var columnWidths = [CGFloat](repeating: 0, count: columnCount)
        for row in rows {
            for c in 0..<columnCount {
                let measured = (c < row.count ? row[c] : blank).size()
                columnWidths[c] = max(columnWidths[c], ceil(measured.width) + cellPadX * 2)
            }
        }

        let natural = columnWidths.reduce(0, +)
        if targetWidth > natural, natural > 0 {
            let slack = targetWidth - natural
            for c in 0..<columnCount {
                columnWidths[c] += slack * (columnWidths[c] / natural)
            }
        } else if targetWidth > 0, natural > targetWidth {
            columnWidths = fittedColumnWidths(natural: columnWidths, target: targetWidth, cellPadX: cellPadX)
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
            border: border,
            cellPadX: cellPadX,
            cellPadY: cellPadY
        )
        guard layout.totalWidth > 0, layout.totalHeight > 0,
              layout.totalWidth < rasterDimensionLimit, layout.totalHeight < rasterDimensionLimit else {
            return nil
        }
        return layout
    }

    /// Smallest content width a shrunk column keeps, so an over-budget table
    /// never collapses a column to a sliver. Columns whose natural content is
    /// already narrower than this keep their natural width.
    public static let minShrunkContentWidth: CGFloat = 32

    /// Shrinks `natural` full column widths so their sum fits `target`, using
    /// max-min fair allocation on the content widths (the padding overhead is
    /// fixed per column): narrow columns keep their natural width while the
    /// widest columns absorb the shortfall, each floored at
    /// `minShrunkContentWidth`. The result may slightly exceed `target` when the
    /// floors bind; the draw pipeline then scales the rasterized grid down to fit.
    private static func fittedColumnWidths(natural: [CGFloat], target: CGFloat, cellPadX: CGFloat) -> [CGFloat] {
        let n = natural.count
        let overhead = CGFloat(n) * cellPadX * 2
        let budget = target - overhead
        let content = natural.map { max(0, $0 - cellPadX * 2) }
        guard budget > 0, content.reduce(0, +) > budget else { return natural }

        var result = [CGFloat](repeating: -1, count: n)
        var remaining = budget
        var unsettled = n
        while unsettled > 0 {
            let fair = remaining / CGFloat(unsettled)
            // Columns that fit within their fair share don't need shrinking.
            let fitting = (0..<n).filter { result[$0] < 0 && content[$0] <= fair }
            if fitting.isEmpty {
                for c in 0..<n where result[c] < 0 {
                    result[c] = max(fair, min(content[c], minShrunkContentWidth))
                }
                break
            }
            for c in fitting {
                result[c] = content[c]
                remaining -= content[c]
                unsettled -= 1
            }
        }
        return result.map { $0 + cellPadX * 2 }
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

    /// A copy of `cell` with the shared wrapping mode and given alignment.
    /// Prefer word boundaries for readable prose; native text layout still
    /// breaks overlong tokens and handles languages without spaces, keeping
    /// measurement and drawing within the same column width.
    public static func wrappedCell(_ cell: NSAttributedString, alignment: NSTextAlignment) -> NSAttributedString {
        let mutable = cell.mutableCopy() as! NSMutableAttributedString
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = cellLineBreakMode
        paragraph.alignment = alignment
        mutable.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: mutable.length))
        return mutable
    }

    /// Rect of the display cell at (`row`, `column`) in native image coords, or
    /// nil if out of range. Matches the image draw loop, which starts each axis
    /// at `border / 2`.
    public func cellRect(row: Int, column: Int) -> CGRect? {
        guard row >= 0, row < rowCount, column >= 0, column < columnCount else { return nil }
        let x = border / 2 + columnWidths[0..<column].reduce(0, +)
        let y = border / 2 + rowHeights[0..<row].reduce(0, +)
        return CGRect(x: x, y: y, width: columnWidths[column], height: rowHeights[row])
    }

    /// The display (row, column) containing `point` (native image coords), or
    /// nil when the point is outside the grid.
    public func cell(at point: CGPoint) -> (row: Int, column: Int)? {
        guard point.x >= 0, point.y >= 0 else { return nil }

        var row = -1
        var y = border / 2
        for r in 0..<rowCount {
            let next = y + rowHeights[r]
            if point.y >= y, point.y < next { row = r; break }
            y = next
        }

        var column = -1
        var x = border / 2
        for c in 0..<columnCount {
            let next = x + columnWidths[c]
            if point.x >= x, point.x < next { column = c; break }
            x = next
        }

        // A point inside the outer half-border (the bands start at
        // border/2) belongs to the adjacent edge cell, not to no cell: the
        // sub-point dead zone fell through to the carrier-caret click path.
        // Points beyond the grid's bounds still resolve to nil.
        if row < 0, point.y < totalHeight {
            if point.y < border { row = 0 } else if point.y >= y { row = rowCount - 1 }
        }
        if column < 0, point.x < totalWidth {
            if point.x < border { column = 0 } else if point.x >= x { column = columnCount - 1 }
        }
        guard row >= 0, column >= 0 else { return nil }
        return (row, column)
    }
}
