import PlatformKit
import MarkdownCore

/// One table layout serves painting and hit testing. In a tall grid the editor
/// paints only the rows intersecting the current slice of the view.
struct MarkdownTableDrawing {
    let layout: MarkdownTableGridLayout
    private let rows: [[NSAttributedString]]
    private let alignments: [MarkdownColumnAlignment]
    private let style: MarkdownTableImageRenderer.Style
    private let hasHeader: Bool

    var size: CGSize { CGSize(width: layout.totalWidth, height: layout.totalHeight) }

    init?(rows: [[NSAttributedString]], alignments: [MarkdownColumnAlignment], style: MarkdownTableImageRenderer.Style,
          targetWidth: CGFloat, hasHeader: Bool, allowsTallGrid: Bool) {
        guard let layout = MarkdownTableGridLayout.measure(rows: rows, targetWidth: targetWidth,
                                                           allowsTallGrid: allowsTallGrid) else { return nil }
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
            let fill: PlatformColor? = hasHeader && row == 0 ? style.headerFill
                : ((row - (hasHeader ? 1 : 0)) % 2 == 1 ? style.zebraFill : nil)
            if let fill {
                fill.setFill()
                PlatformBezierPath(rect: CGRect(x: 0, y: top, width: width, height: firstCell.height)).fill()
            }
            for (column, cell) in rows[row].enumerated() {
                guard let rect = layout.cellRect(row: row, column: column) else { continue }
                let alignment = alignments.indices.contains(column) ? alignments[column] : .none
                let wrapped = MarkdownTableGridLayout.wrappedCell(cell, alignment: Self.textAlignment(for: alignment))
                let content = rect.insetBy(dx: layout.cellPadX, dy: 0)
                Self.drawCell(wrapped, in: CGRect(x: content.minX, y: content.minY, width: max(1, content.width), height: content.height))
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

    /// Draws one cell's wrapped attributed string, vertically centered in its
    /// row box, through a TextKit 1 `NSLayoutManager`.
    ///
    /// This deliberately does NOT use `NSAttributedString.draw(with:)`: the
    /// NSStringDrawing path renders text, backgrounds (highlight), and
    /// strikethrough/underline, but silently drops an image-only
    /// `NSTextAttachment` — so an inline-math cell (whose `$…$` is replaced by a
    /// typeset math attachment in `styledTableCell`) came out blank. An
    /// `NSLayoutManager` renders the attachment's image while still drawing every
    /// other styled run, and its `usedRect` gives the centering height the old
    /// `boundingRect` path supplied. The horizontal alignment is carried by the
    /// cell's paragraph style against the container width.
    private static func drawCell(_ attributed: NSAttributedString, in cellRect: CGRect) {
        guard attributed.length > 0 else { return }
        let storage = NSTextStorage(attributedString: attributed)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: cellRect.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        let glyphRange = layoutManager.glyphRange(for: container)
        let used = layoutManager.usedRect(for: container)
        let originY = cellRect.minY + max(0, (cellRect.height - used.height) / 2)
        let origin = CGPoint(x: cellRect.minX, y: originY)
        layoutManager.drawBackground(forGlyphRange: glyphRange, at: origin)
        layoutManager.drawGlyphs(forGlyphRange: glyphRange, at: origin)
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
    case raster(PlatformImage, MarkdownTableGridLayout)
    case drawing(MarkdownTableDrawing)

    var layout: MarkdownTableGridLayout {
        switch self {
        case let .raster(_, layout): return layout
        case let .drawing(drawing): return drawing.layout
        }
    }

    var image: PlatformImage? {
        if case let .raster(image, _) = self { return image }
        return nil
    }

    var size: CGSize { CGSize(width: layout.totalWidth, height: layout.totalHeight) }
}
