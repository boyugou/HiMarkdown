import MarkdownCore
import PlatformKit

/// One table layout serves painting and hit testing. In a tall grid the editor
/// paints only the rows intersecting the current slice of the view.
struct MarkdownTableDrawing {
    let layout: MarkdownTableGridLayout
    private let rows: [[MarkdownTableCellPresentation]]
    private let alignments: [MarkdownColumnAlignment]
    private let style: MarkdownTableImageRenderer.Style
    private let hasHeader: Bool

    var size: CGSize { CGSize(width: layout.totalWidth, height: layout.totalHeight) }

    init?(
        rows: [[MarkdownTableCellPresentation]],
        alignments: [MarkdownColumnAlignment],
        style: MarkdownTableImageRenderer.Style,
        targetWidth: CGFloat,
        hasHeader: Bool,
        allowsTallGrid: Bool
    ) {
        guard let layout = MarkdownTableGridLayout.measure(
            rows: rows.map { $0.map(\.text) },
            targetWidth: targetWidth,
            allowsTallGrid: allowsTallGrid
        ) else { return nil }
        self.layout = layout
        self.rows = rows
        self.alignments = alignments
        self.style = style
        self.hasHeader = hasHeader
    }

    /// The graphics context's origin is the grid's top-left corner.
    func draw(clip: CGRect, pixelScale: CGFloat) {
        let visibleRows = layout.rowsIntersecting(clip)
        guard !visibleRows.isEmpty else { return }
        let width = size.width
        let height = size.height
        let border = layout.border
        let halfPixel = 0.5 / pixelScale
        func snap(_ value: CGFloat) -> CGFloat {
            (value * pixelScale).rounded() / pixelScale + halfPixel
        }

        let path = PlatformBezierPath()
        path.lineWidth = border
        for row in visibleRows {
            guard let firstCell = layout.cellRect(row: row, column: 0) else { continue }
            let top = firstCell.minY - border / 2
            let fill: PlatformColor? = hasHeader && row == 0
                ? style.headerFill
                : ((row - (hasHeader ? 1 : 0)) % 2 == 1 ? style.zebraFill : nil)
            if let fill {
                fill.setFill()
                PlatformBezierPath(rect: CGRect(x: 0, y: top, width: width, height: firstCell.height)).fill()
            }
            for column in rows[row].indices {
                laidOutCell(row: row, column: column)?.draw()
            }
            let y = min(snap(top), height - halfPixel)
            path.move(to: CGPoint(x: 0, y: y))
            path.line(to: CGPoint(x: width, y: y))
        }
        if visibleRows.upperBound == layout.rowCount {
            let y = min(snap(height - border), height - halfPixel)
            path.move(to: CGPoint(x: 0, y: y))
            path.line(to: CGPoint(x: width, y: y))
        }

        // Draw only the visible vertical span, even if a grid fills many screens.
        let top = max(0, clip.minY - border)
        let bottom = min(height, clip.maxY + border)
        var edge: CGFloat = 0
        for column in 0...layout.columnCount {
            let x = min(snap(edge), width - halfPixel)
            path.move(to: CGPoint(x: x, y: top))
            path.line(to: CGPoint(x: x, y: bottom))
            if column < layout.columnCount { edge += layout.columnWidths[column] }
        }
        style.gridColor.setStroke()
        path.stroke()
    }

    func editingCaretOffset(at point: CGPoint, row: Int, column: Int) -> Int? {
        guard let cell = laidOutCell(row: row, column: column) else { return nil }
        return rows[row][column].editingOffset(forRenderedOffset: cell.insertionOffset(at: point))
    }

    private func laidOutCell(row: Int, column: Int) -> MarkdownTableLaidOutCell? {
        guard rows.indices.contains(row), rows[row].indices.contains(column),
              let rect = layout.cellRect(row: row, column: column) else { return nil }
        let alignment = alignments.indices.contains(column) ? alignments[column] : .none
        let wrapped = MarkdownTableGridLayout.wrappedCell(
            rows[row][column].text,
            alignment: Self.textAlignment(for: alignment)
        )
        return MarkdownTableLaidOutCell(text: wrapped, cellRect: rect.insetBy(dx: layout.cellPadX, dy: 0))
    }

    private static func textAlignment(for alignment: MarkdownColumnAlignment) -> NSTextAlignment {
        switch alignment {
        case .right: return .right
        case .center: return .center
        case .left, .none: return .left
        }
    }
}

/// The carrier uses the same cell geometry whether the grid fits in a cached
/// image or is painted in slices by the editor.
enum MarkdownTableGridContent {
    case raster(PlatformImage, MarkdownTableGridLayout, drawing: MarkdownTableDrawing? = nil)
    case drawing(MarkdownTableDrawing)

    var layout: MarkdownTableGridLayout {
        switch self {
        case let .raster(_, layout, _): return layout
        case let .drawing(drawing): return drawing.layout
        }
    }

    var image: PlatformImage? {
        if case let .raster(image, _, _) = self { return image }
        return nil
    }

    var cellDrawing: MarkdownTableDrawing? {
        switch self {
        case let .raster(_, _, drawing): return drawing
        case let .drawing(drawing): return drawing
        }
    }

    var size: CGSize { CGSize(width: layout.totalWidth, height: layout.totalHeight) }
}
