import PlatformKit
import MarkdownCore

/// Grid layout for LaTeX matrix-family and `cases` environments, rendered into
/// an `PlatformImage` using AppKit drawing. Each cell's content is converted with the
/// shared inline-math renderer, so the symbol table is not duplicated here.
///
/// Supported environments and the delimiters drawn around the grid:
/// - `matrix`  -- none
/// - `pmatrix` -- `(` `)` parentheses
/// - `bmatrix` -- `[` `]` square brackets
/// - `Bmatrix` -- `{` `}` curly braces
/// - `vmatrix` -- `|` `|` single bars
/// - `Vmatrix` -- `‖` `‖` double bars
/// - `cases`   -- left `{` only, cells left-aligned, no right delimiter
///
/// Delimiters are stroked as vector paths scaled to the grid height; no glyph
/// stretching is used. Matrix cells are centered in their column; `cases` cells
/// are left-aligned.
public enum MathGridLayout {
    /// The delimiter style drawn on each side of a grid.
    public enum Delimiter {
        case none
        case paren
        case bracket
        case brace
        case bar
        case doubleBar
    }

    /// A parsed environment: the delimiters to draw and the rows of cell
    /// sources (already split on top-level `\\` and `&`). `cases` left-aligns;
    /// matrix-family environments center each cell in its column.
    public struct Environment {
        let left: Delimiter
        let right: Delimiter
        let leftAligned: Bool
        let rows: [[String]]
    }

    /// Maps a `\begin{NAME}` environment name to its delimiters and alignment,
    /// or `nil` if the name is not a supported grid environment.
    public static func descriptor(for name: String) -> (left: Delimiter, right: Delimiter, leftAligned: Bool)? {
        switch name {
        case "matrix": return (.none, .none, false)
        case "pmatrix": return (.paren, .paren, false)
        case "bmatrix": return (.bracket, .bracket, false)
        case "Bmatrix": return (.brace, .brace, false)
        case "vmatrix": return (.bar, .bar, false)
        case "Vmatrix": return (.doubleBar, .doubleBar, false)
        case "cases": return (.brace, .none, true)
        default: return nil
        }
    }

    /// Splits an environment body into rows on top-level `\\` and each row into
    /// cells on top-level `&`, respecting `{...}` brace depth so braced groups
    /// (such as `\frac{a}{b}`) are not split internally. Trailing empty rows
    /// (from a final `\\`) are dropped; cells are trimmed of surrounding space.
    public static func splitCells(_ body: String) -> [[String]] {
        let chars = Array(body)
        var rows: [[String]] = []
        var currentRow: [String] = []
        var cell = ""
        var depth = 0
        var index = 0
        while index < chars.count {
            let ch = chars[index]
            if ch == "{" {
                depth += 1
                cell.append(ch)
                index += 1
            } else if ch == "}" {
                depth = max(0, depth - 1)
                cell.append(ch)
                index += 1
            } else if depth == 0, ch == "&" {
                currentRow.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
                index += 1
            } else if depth == 0, ch == "\\", index + 1 < chars.count, chars[index + 1] == "\\" {
                currentRow.append(cell.trimmingCharacters(in: .whitespaces))
                rows.append(currentRow)
                currentRow = []
                cell = ""
                index += 2
            } else {
                cell.append(ch)
                index += 1
            }
        }
        currentRow.append(cell.trimmingCharacters(in: .whitespaces))
        rows.append(currentRow)
        // Drop trailing rows that are entirely empty (e.g. a final `\\`).
        while let last = rows.last, last.allSatisfy({ $0.isEmpty }) {
            rows.removeLast()
        }
        return rows
    }

    /// Renders a parsed environment into an image plus its alignment axis (the
    /// vertical center, so the caller can sit the grid on the math axis), or
    /// `nil` if the grid is empty.
    public static func render(
        _ environment: Environment, pointSize: CGFloat, color: PlatformColor
    ) -> (image: PlatformImage, axis: CGFloat)? {
        let rows = environment.rows
        guard !rows.isEmpty, rows.contains(where: { !$0.isEmpty }) else { return nil }

        let columnCount = rows.map(\.count).max() ?? 0
        guard columnCount > 0 else { return nil }

        // Measure every cell up front; per-column width and per-row height. Cells
        // are kept as attributed strings and drawn directly into the (flipped)
        // grid context below — NOT pre-rasterized to images. NSAttributedString
        // honors the flipped context, so a cell lands at its computed row/column
        // origin in the right orientation; pre-rasterizing and image-drawing the
        // cell instead inverted the rows (top row drawn at the bottom).
        var cells: [[(attributed: NSAttributedString, size: CGSize)]] = []
        var columnWidths = [CGFloat](repeating: 0, count: columnCount)
        var rowHeights = [CGFloat](repeating: 0, count: rows.count)
        for (r, row) in rows.enumerated() {
            var rendered: [(attributed: NSAttributedString, size: CGSize)] = []
            for c in 0..<columnCount {
                let source = c < row.count ? row[c] : ""
                let attributed = InlineMathRenderer.attributedString(
                    forLatex: source, pointSize: pointSize, color: color
                )
                let measured = attributed.size()
                let size = CGSize(
                    width: ceil(max(measured.width, 1)),
                    height: ceil(max(measured.height, pointSize))
                )
                rendered.append((attributed, size))
                columnWidths[c] = max(columnWidths[c], size.width)
                rowHeights[r] = max(rowHeights[r], size.height)
            }
            cells.append(rendered)
        }

        let columnGap: CGFloat = max(8, pointSize * 0.6)
        let rowGap: CGFloat = max(4, pointSize * 0.3)
        let gridWidth = columnWidths.reduce(0, +) + columnGap * CGFloat(columnCount - 1)
        let gridHeight = rowHeights.reduce(0, +) + rowGap * CGFloat(rows.count - 1)

        let delimiterWidth = MathGridDelimiter.width(for: gridHeight, pointSize: pointSize)
        let leftWidth = environment.left == .none ? 0 : delimiterWidth
        let rightWidth = environment.right == .none ? 0 : delimiterWidth
        let outerPad: CGFloat = max(2, pointSize * 0.2)
        let totalWidth = leftWidth + outerPad + gridWidth + outerPad + rightWidth
        let totalHeight = gridHeight + outerPad * 2

        // Both draw paths use a top-left, y-down context (macOS
        // `lockFocusFlipped(true)`, iOS `UIGraphicsImageRenderer`), so the cell
        // and delimiter geometry below is identical on both platforms.
        let drawContents = {
            // Draw cells.
            let gridOriginX = leftWidth + outerPad
            let gridOriginY = outerPad
            var y = gridOriginY
            for (r, row) in cells.enumerated() {
                var x = gridOriginX
                for c in 0..<columnCount {
                    let cell = row[c]
                    let cellX: CGFloat
                    if environment.leftAligned {
                        cellX = x
                    } else {
                        cellX = x + (columnWidths[c] - cell.size.width) / 2
                    }
                    let cellY = y + (rowHeights[r] - cell.size.height) / 2
                    cell.attributed.draw(at: CGPoint(x: cellX, y: cellY))
                    x += columnWidths[c] + columnGap
                }
                y += rowHeights[r] + rowGap
            }

            // Draw delimiters spanning the full grid height.
            color.setStroke()
            MathGridDelimiter.draw(
                environment.left, atLeft: true,
                x: 0, top: gridOriginY, height: gridHeight,
                slotWidth: leftWidth, pointSize: pointSize
            )
            MathGridDelimiter.draw(
                environment.right, atLeft: false,
                x: leftWidth + outerPad + gridWidth + outerPad, top: gridOriginY, height: gridHeight,
                slotWidth: rightWidth, pointSize: pointSize
            )
        }

        let size = CGSize(width: ceil(totalWidth), height: ceil(totalHeight))
        #if canImport(AppKit)
        let image = PlatformImage(size: size)
        image.lockFocusFlipped(true)
        drawContents()
        image.unlockFocus()
        #else
        let image = PlatformGraphics.image(size: size) { _ in drawContents() }
        #endif
        return (image, image.size.height / 2)
    }
}

/// Draws scaled vector delimiters for `MathGridLayout`. Each delimiter is
/// stroked into the current flipped context within a horizontal slot of the
/// given width, spanning `height` from `top` downward. `atLeft` orients the
/// shape (parentheses, brackets, and braces are mirrored for the right side).
public enum MathGridDelimiter {
    /// Horizontal space a delimiter of the given grid height needs.
    public static func width(for height: CGFloat, pointSize: CGFloat) -> CGFloat {
        max(pointSize * 0.45, height * 0.16)
    }

    public static func draw(
        _ delimiter: MathGridLayout.Delimiter, atLeft: Bool,
        x: CGFloat, top: CGFloat, height: CGFloat, slotWidth: CGFloat, pointSize: CGFloat
    ) {
        guard delimiter != .none, slotWidth > 0, height > 0 else { return }
        let thickness = max(1, pointSize * 0.06)
        let bottom = top + height
        // For the left side the shape opens to the right (spine near `x`); for
        // the right side it opens to the left (spine near `x + slotWidth`).
        let spineX = atLeft ? x + thickness : x + slotWidth - thickness
        let lipX = atLeft ? x + slotWidth : x
        let path = PlatformBezierPath()
        path.lineWidth = thickness
        path.lineCapStyle = .round
        path.lineJoinStyle = .round

        switch delimiter {
        case .none:
            return
        case .bracket:
            path.move(to: CGPoint(x: lipX, y: top))
            path.line(to: CGPoint(x: spineX, y: top))
            path.line(to: CGPoint(x: spineX, y: bottom))
            path.line(to: CGPoint(x: lipX, y: bottom))
        case .paren:
            // Tips meet the content side (`lipX`); the belly bows toward the
            // outer edge of the slot. Control points sit just past the outer
            // edge so the curve reads as a rounded parenthesis.
            let outerX = atLeft ? x : x + slotWidth
            path.move(to: CGPoint(x: lipX, y: top))
            path.curve(
                to: CGPoint(x: lipX, y: bottom),
                controlPoint1: CGPoint(x: outerX, y: top + height * 0.1),
                controlPoint2: CGPoint(x: outerX, y: bottom - height * 0.1)
            )
        case .brace:
            let midY = (top + bottom) / 2
            let waist = atLeft ? x : x + slotWidth
            path.move(to: CGPoint(x: lipX, y: top))
            path.curve(
                to: CGPoint(x: spineX, y: (top + midY) / 2),
                controlPoint1: CGPoint(x: spineX, y: top),
                controlPoint2: CGPoint(x: spineX, y: (top + midY) / 2)
            )
            path.line(to: CGPoint(x: spineX, y: midY - thickness))
            path.line(to: CGPoint(x: waist, y: midY))
            path.line(to: CGPoint(x: spineX, y: midY + thickness))
            path.line(to: CGPoint(x: spineX, y: (bottom + midY) / 2))
            path.curve(
                to: CGPoint(x: lipX, y: bottom),
                controlPoint1: CGPoint(x: spineX, y: bottom),
                controlPoint2: CGPoint(x: spineX, y: bottom)
            )
        case .bar:
            let barX = x + slotWidth / 2
            path.move(to: CGPoint(x: barX, y: top))
            path.line(to: CGPoint(x: barX, y: bottom))
        case .doubleBar:
            let gap = max(2, slotWidth * 0.25)
            let centerX = x + slotWidth / 2
            for barX in [centerX - gap / 2, centerX + gap / 2] {
                path.move(to: CGPoint(x: barX, y: top))
                path.line(to: CGPoint(x: barX, y: bottom))
            }
        }
        path.stroke()
    }
}
