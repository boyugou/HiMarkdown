import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Vertical space reserved above an active table's first row so the floating
    /// table toolbar — shown only while the caret is inside the table — sits in
    /// the opened gap instead of covering the content on the line above. Sized
    /// to the toolbar's 28pt height plus its 4pt offset plus a small margin.
    static let activeTableToolbarReservation: CGFloat = 36

    /// Applies the parsed column alignment to a table header or data row.
    ///
    /// Alignment is carried as `NSParagraphStyle.alignment` on each cell's
    /// character range, leaving the source text untouched. TextKit resolves
    /// paragraph attributes at the line level, so when a row mixes alignments
    /// the cell ranges still record the intended per-column alignment for any
    /// consumer that inspects the attributed string; visually a row that mixes
    /// alignments follows the alignment of its last cell, while a uniformly
    /// aligned row renders as authored. Columns without colons map to
    /// `.natural` (the editor's default direction).
    func applyTableCellAlignment(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String
    ) {
        guard let alignments = block.columnAlignments, !alignments.isEmpty else { return }
        let cellRanges = tableCellRanges(for: block.sourceRange, source: source)
        guard !cellRanges.isEmpty else { return }

        for (columnIndex, cellRange) in cellRanges.enumerated() {
            // Clamp rows that have fewer or more cells than declared columns.
            let alignment = columnIndex < alignments.count ? alignments[columnIndex] : .none
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = CGFloat(settings.lineHeightMultiple)
            paragraph.alignment = textAlignment(for: alignment)
            attributed.addAttribute(.paragraphStyle, value: paragraph, range: cellRange)
        }
    }

    /// Opens vertical space above an active table's first source row so the
    /// floating table toolbar clears the line above. Applied only to the row a
    /// table shows as editable pipe source — i.e. while the caret is inside the
    /// table (concealed grid tables build no source row and keep their normal
    /// block spacing). Carries `paragraphSpacingBefore` on the row's first
    /// character; TextKit reads spacing-before from the paragraph's start, so
    /// the per-cell alignment styles applied across the rest of the row stay
    /// intact.
    func reserveActiveTableToolbarSpace(
        to attributed: NSMutableAttributedString,
        firstRowRange: NSRange
    ) {
        guard firstRowRange.location != NSNotFound,
              firstRowRange.length > 0,
              NSMaxRange(firstRowRange) <= attributed.length else { return }

        let anchor = MarkdownRenderRange.firstCharacter(of: firstRowRange, in: attributed.string as NSString)
        let existing = attributed.attribute(
            .paragraphStyle,
            at: anchor.location,
            effectiveRange: nil
        ) as? NSParagraphStyle
        let paragraph = (existing?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
        paragraph.paragraphSpacingBefore = MarkdownAttributeRenderer.activeTableToolbarReservation
        attributed.addAttribute(.paragraphStyle, value: paragraph, range: anchor)
    }

    private func textAlignment(for alignment: MarkdownColumnAlignment) -> NSTextAlignment {
        switch alignment {
        case .none: return .natural
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }

    /// Splits a table row's source range into per-cell character ranges by
    /// scanning for unescaped `|` boundaries, ignoring leading/trailing pipes.
    private func tableCellRanges(for rowRange: NSRange, source: String) -> [NSRange] {
        let nsSource = source as NSString
        guard rowRange.location != NSNotFound,
              rowRange.length > 0,
              NSMaxRange(rowRange) <= nsSource.length else { return [] }

        // Trim trailing newline so pipe scanning stays on the row's own line.
        var scanEnd = NSMaxRange(rowRange)
        while scanEnd > rowRange.location {
            let ch = nsSource.character(at: scanEnd - 1)
            if ch == unichar(UInt8(ascii: "\n")) || ch == unichar(UInt8(ascii: "\r")) {
                scanEnd -= 1
            } else {
                break
            }
        }

        // Only unescaped `|` separate cells; a `\|` is a literal pipe inside a
        // cell (the pipe-table escape rule), matching the escape-aware splitting used for the grid
        // image and HTML export, so per-column alignment stays in step.
        var boundaries: [Int] = []
        var escaped = false
        for position in rowRange.location..<scanEnd {
            let ch = nsSource.character(at: position)
            if escaped {
                escaped = false
            } else if ch == unichar(UInt8(ascii: "\\")) {
                escaped = true
            } else if ch == unichar(UInt8(ascii: "|")) {
                boundaries.append(position)
            }
        }

        // Cells are the segments between consecutive boundaries — plus, for
        // a row WITHOUT outer pipes (`a | b | c`, legal per common Markdown rules), the text
        // before the first pipe and after the last, which are that row's
        // first and last cells. Skipping them shifted every alignment index.
        var ranges: [NSRange] = []
        guard let firstBoundary = boundaries.first, let lastBoundary = boundaries.last else { return [] }
        let leading = NSRange(location: rowRange.location, length: firstBoundary - rowRange.location)
        if !rangeIsBlank(leading, in: nsSource) {
            ranges.append(leading)
        }
        for index in 0..<max(0, boundaries.count - 1) {
            let start = boundaries[index] + 1
            let end = boundaries[index + 1]
            if end >= start {
                ranges.append(NSRange(location: start, length: end - start))
            }
        }
        let trailing = NSRange(location: lastBoundary + 1, length: scanEnd - lastBoundary - 1)
        if !rangeIsBlank(trailing, in: nsSource) {
            ranges.append(trailing)
        }
        return ranges
    }

    private func rangeIsBlank(_ range: NSRange, in source: NSString) -> Bool {
        guard range.length > 0 else { return true }
        for position in range.location..<NSMaxRange(range) {
            let ch = source.character(at: position)
            if ch != unichar(UInt8(ascii: " ")), ch != unichar(UInt8(ascii: "\t")) {
                return false
            }
        }
        return true
    }
}
