import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// In-editor table grid: a concealed table (caret outside it) renders as a
/// single block-image glyph (`.hiMarkdownBlockImageGlyph`) over the table range with the pipe source
/// collapsed; the caret entering the table reveals the editable source. Source
/// text is preserved byte-for-byte in both states.
@MainActor
final class MarkdownTableGridRenderingTests: XCTestCase {
    private let table = """
    | Name | Score |
    |:-----|------:|
    | Alpha | 10 |
    | Beta | 200 |
    """

    /// The concealed table grid is a manually-drawn block-image glyph
    /// (`.hiMarkdownBlockImageGlyph`), not an `NSTextAttachment` — TextKit 2
    /// strips attachments off non-U+FFFC characters.
    private func tableAttachments(in attributed: NSAttributedString) -> [MarkdownBlockImageGlyph] {
        var found: [MarkdownBlockImageGlyph] = []
        attributed.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: NSRange(
            location: 0,
            length: attributed.length
        )) { value, _, _ in
            if let glyph = value as? MarkdownBlockImageGlyph { found.append(glyph) }
        }
        return found
    }

    private func attachmentCount(in attributed: NSAttributedString) -> Int {
        var count = 0
        attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributed.length)) { value, _, _ in
            if value != nil { count += 1 }
        }
        return count
    }

    func testCellBreaksUseRealLinesForDrawingMeasurementAndCopy() {
        let renderer = MarkdownAttributeRenderer()
        let cell = renderer.styledTableCell("**one<br>two**<BR />`<br>`", isHeader: false)
        XCTAssertEqual(cell.string, "**one\ntwo**\n`<br>`")
        let short = renderer.styledTableCell("one", isHeader: false)
        let grid = MarkdownTableGridLayout.measure(rows: [[short], [cell]], targetWidth: 280)
        XCTAssertGreaterThan(grid?.rowHeights[1] ?? 0, (grid?.rowHeights[0] ?? 0) + 15)
    }

    func testStyledCellTypesetsInlineMathWhenRenderMathIsOn() {
        let renderer = MarkdownAttributeRenderer()
        // With renderMath on, `$E=mc^2$` becomes a single math-image attachment
        // (the `$` delimiters and the LaTeX are replaced by one glyph).
        let typeset = renderer.styledTableCell("$E=mc^2$", isHeader: false, renderMath: true)
        XCTAssertEqual(attachmentCount(in: typeset), 1, "inline math typesets to one attachment glyph")
        XCTAssertFalse(typeset.string.contains("$"), "the math delimiters are not shown literally")

        // With renderMath off (the cheap cap-check path), no attachment is built;
        // the content is styled as code text instead.
        let textOnly = renderer.styledTableCell("$E=mc^2$", isHeader: false, renderMath: false)
        XCTAssertEqual(attachmentCount(in: textOnly), 0, "the cap-check path builds no math image")
    }

    /// The grid raster must actually paint the inline-math attachment, not just
    /// place it in the cell string. The raster uses a TextKit 1 `NSLayoutManager`,
    /// which sizes/draws an attachment through its cell; an image-only attachment
    /// with no cell lays out at ~1pt and the cell comes out blank. This compares
    /// the rendered pixels of a math cell against an empty cell to prove the math
    /// reaches the bitmap.
    func testGridRasterPaintsInlineMathIntoTheCell() throws {
        let renderer = MarkdownAttributeRenderer()
        let alignments: [MarkdownColumnAlignment] = [.left, .right]

        func paintedPixels(inNotesColumnOf cells: [[String]]) throws -> Int {
            guard let image = renderer.tableGridImage(cells: cells, alignments: alignments, contentWidth: 320),
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff) else {
                throw XCTSkip("grid image unavailable in this environment")
            }
            // Count non-transparent pixels in the last data row's right half (the
            // Notes column), excluding the thin grid lines near the edges.
            let x0 = rep.pixelsWide / 2 + 4
            let x1 = rep.pixelsWide - 4
            let y0 = rep.pixelsHigh * 2 / 3 + 4
            let y1 = rep.pixelsHigh - 4
            var painted = 0
            for x in x0..<x1 {
                for y in y0..<y1 where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 {
                    painted += 1
                }
            }
            return painted
        }

        let mathPixels = try paintedPixels(inNotesColumnOf: [
            ["Feature", "Notes"],
            ["---", "---"],
            ["Math", "$a^2$"],
        ])
        let emptyPixels = try paintedPixels(inNotesColumnOf: [
            ["Feature", "Notes"],
            ["---", "---"],
            ["Math", ""],
        ])
        XCTAssertGreaterThan(
            mathPixels, emptyPixels + 20,
            "the typeset math must paint visible glyph pixels into the cell, not lay out blank"
        )
    }

    func testTableGridRasterizesMorePixelsWhenZoomMultiplierRaised() throws {
        let cells = [["Alpha", "Beta"], ["---", "---"], ["1", "one"]]
        let alignments: [MarkdownColumnAlignment] = [.left, .left]
        func pixelsWide(_ multiplier: CGFloat) throws -> Int {
            let r = MarkdownAttributeRenderer(settings: EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                imageRasterScaleMultiplier: multiplier
            ))
            guard let image = r.tableGridImage(cells: cells, alignments: alignments, contentWidth: 320),
                  let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else {
                throw XCTSkip("grid image unavailable in this environment")
            }
            return rep.pixelsWide
        }
        let base = try pixelsWide(1)
        let zoomed = try pixelsWide(2)
        // The renderer now rasterizes at the requested scale (not the fixed screen
        // scale), so multiplier 2 doubles the backing pixels — a 2x pinch stays crisp.
        XCTAssertEqual(Double(zoomed), Double(base) * 2, accuracy: Double(base) * 0.15, "base=\(base) zoomed=\(zoomed)")
    }

    func testTableRasterRendersHeaderRowAtTopUpright() throws {
        // The flipped CGContext rasterizer must draw the header row (row 0) at the
        // TOP of the image, not upside down at the bottom. A distinctive red header
        // fill makes the orientation checkable from pixels.
        let cell: (String) -> NSAttributedString = {
            NSAttributedString(
                string: $0,
                attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black]
            )
        }
        let rows = [[cell("Head")], [cell("body")]]
        let style = MarkdownTableImageRenderer.Style(gridColor: .black, headerFill: .red, zebraFill: .clear)
        guard let image = MarkdownTableImageRenderer.image(
                  rows: rows,
                  alignments: [.left],
                  style: style,
                  targetWidth: 160,
                  scale: 2
              ),
              let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else {
            throw XCTSkip("raster unavailable in this environment")
        }
        // colorAt uses a top-left origin (small y = top), matching the existing
        // last-data-row probe in testGridRasterPaintsInlineMathIntoTheCell.
        let topRed = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 8)?.redComponent ?? 0
        let bottomRed = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh * 7 / 8)?.redComponent ?? 0
        XCTAssertGreaterThan(topRed, 0.5, "the header fill (red) must paint at the top, not flipped to the bottom")
        XCTAssertLessThan(bottomRed, 0.5, "the bottom (body) row is not the header fill")
    }

    func testStyledCellDoesNotStripDelimitersForUnstyledSpans() {
        // A footnote reference is not styled by the grid; its `[^1]` markup must
        // stay visible rather than being concealed to leave bare, confusing text.
        let renderer = MarkdownAttributeRenderer()
        let cell = renderer.styledTableCell("see [^note]", isHeader: false, renderMath: true)
        XCTAssertTrue(cell.string.contains("[^note]"), "unstyled span keeps its literal markup")
    }

    func testStyledCellHighlightConcealsDelimitersAndTintsBackground() {
        let renderer = MarkdownAttributeRenderer()
        let cell = renderer.styledTableCell("a ==hot== b", isHeader: false, renderMath: true)
        XCTAssertFalse(cell.string.isEmpty)
        let hotRange = (cell.string as NSString).range(of: "hot")
        XCTAssertNotEqual(hotRange.location, NSNotFound)
        let bg = cell.attribute(.backgroundColor, at: hotRange.location, effectiveRange: nil) as? NSColor
        XCTAssertNotNil(bg, "highlighted text carries a background tint")
        // The `==` delimiters are concealed (clear, near-zero font).
        let openMarker = (cell.string as NSString).range(of: "==")
        let markerColor = cell.attribute(.foregroundColor, at: openMarker.location, effectiveRange: nil) as? NSColor
        XCTAssertEqual(markerColor, NSColor.clear, "highlight delimiters are concealed")
    }

    func testTableGridFillsAndScalesWithColumnWidth() {
        let source = "Intro.\n\n\(table)\n\nAfter."
        func gridWidth(at width: CGFloat) -> CGFloat {
            let rendered = MarkdownAttributeRenderer().render(
                source,
                width: width,
                activeRanges: [NSRange(location: 0, length: 0)]
            )
            return tableAttachments(in: rendered).first?.drawSize.width ?? 0
        }
        let wide = gridWidth(at: 800)
        let narrow = gridWidth(at: 400)

        XCTAssertGreaterThan(wide, narrow, "the table grid grows with the text column width")
        XCTAssertGreaterThan(wide, 800 * 0.9, "the table fills most of the 800pt column rather than a fixed ~660pt")
        XCTAssertLessThanOrEqual(wide, 800, "the table never exceeds the column width")
    }

    func testConcealedTableInstallsOneGridAttachment() {
        let source = "Intro paragraph.\n\n\(table)\n\nAfter."
        // Caret in the intro paragraph — outside the table.
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        XCTAssertEqual(tableAttachments(in: rendered).count, 1)
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testConcealedTableRowWithInlineCodeCarriesNoInlineCodeBadge() {
        // A concealed table row whose cell contains inline code must not retain
        // the `.hiMarkdownInlineCode` marker, or the badge drawer paints a stray
        // pill in the ~0.01pt gap below the grid image.
        let codeTable = """
        | Name | Field |
        |:-----|:------|
        | Alpha | `code` |
        """
        let source = "Intro paragraph.\n\n\(codeTable)\n\nAfter."
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        var inlineCodeRuns = 0
        rendered.enumerateAttribute(.hiMarkdownInlineCode, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value != nil { inlineCodeRuns += 1 }
        }
        XCTAssertEqual(inlineCodeRuns, 0, "concealed table rows strip inline-code badge markers")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    /// The carrier paragraph's first-line head indents for every installed grid
    /// glyph, in source order.
    private func gridCarrierIndents(in attributed: NSAttributedString) -> [CGFloat] {
        var indents: [(Int, CGFloat)] = []
        attributed.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: NSRange(
            location: 0,
            length: attributed.length
        )) { v, r, _ in
            guard v != nil else { return }
            let ps = attributed.attribute(.paragraphStyle, at: r.location, effectiveRange: nil) as? NSParagraphStyle
            indents.append((r.location, ps?.firstLineHeadIndent ?? 0))
        }
        return indents.sorted { $0.0 < $1.0 }.map(\.1)
    }

    func testListIndentedTableGridIsInsetToItsSourceColumn() {
        // A table written under a list item parses as a sibling top-level table
        // whose rows carry the list's leading indent. The grid must inherit that
        // indent so it aligns under the list content instead of jumping to the
        // left margin; a flush-left table must stay at zero.
        let indented = """
        - First item with a nested table:

          | Name | Score |
          |:-----|------:|
          | Alpha | 10 |

        - Second item.
        """
        let rendered = MarkdownAttributeRenderer().render(
            indented,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        let indents = gridCarrierIndents(in: rendered)
        XCTAssertEqual(indents.count, 1, "the indented table grids")
        XCTAssertGreaterThan(indents.first ?? 0, 0, "the grid is inset to match its 2-space source indent")
        XCTAssertEqual(rendered.string, indented, "source fidelity preserved")

        let flush = "| Name | Score |\n|:-----|------:|\n| Alpha | 10 |"
        let flushRendered = MarkdownAttributeRenderer().render(
            flush,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        XCTAssertEqual(gridCarrierIndents(in: flushRendered), [0], "a flush-left table grid stays at the left margin")
    }

    func testConcealedQuotedTableRowWithInlineCodeCarriesNoInlineCodeBadge() {
        // A quoted (blockquote) table renders as a grid the same way a top-level
        // one does, so a `\`code\`` cell must likewise lose its `.hiMarkdownInlineCode`
        // marker once concealed. The quoted styler runs in the block-style pass
        // (before inline styling re-stamps the overlay), so this guards the
        // after-inline re-run that strips it.
        let source = """
        Intro paragraph.

        > | Name | Field |
        > |:-----|:------|
        > | Alpha | `code` |

        After.
        """
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: 0)]
        )
        XCTAssertFalse(tableAttachments(in: rendered).isEmpty, "quoted table renders as a grid image")
        var inlineCodeRuns = 0
        rendered.enumerateAttribute(.hiMarkdownInlineCode, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, _ in
            if value != nil { inlineCodeRuns += 1 }
        }
        XCTAssertEqual(inlineCodeRuns, 0, "concealed quoted-table rows strip inline-code badge markers")
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testCaretInsideQuotedTableKeepsTheEditableGrid() {
        let source = """
        Intro paragraph.

        > | Name | Field |
        > |:-----|:------|
        > | Alpha | one |

        After.
        """
        let bodyLocation = (source as NSString).range(of: "Alpha").location
        let rendered = MarkdownAttributeRenderer().render(
            source, width: 800, activeRanges: [NSRange(location: bodyLocation, length: 0)]
        )
        XCTAssertFalse(tableAttachments(in: rendered).isEmpty, "a caret alone must not reveal quoted table source")
        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: bodyLocation, effectiveRange: nil) as? NSColor,
            NSColor.clear
        )
        XCTAssertEqual(rendered.string, source, "source fidelity preserved")
    }

    func testCaretOutsideQuotedTableStaysFrozenAsAGrid() {
        let source = """
        Intro paragraph.

        > | Name | Field |
        > |:-----|:------|
        > | Alpha | one |

        After.
        """
        let afterLocation = (source as NSString).range(of: "After").location
        let rendered = MarkdownAttributeRenderer().render(
            source, width: 800, activeRanges: [NSRange(location: afterLocation, length: 0)]
        )
        XCTAssertFalse(
            tableAttachments(in: rendered).isEmpty,
            "caret elsewhere in the document keeps the quoted table frozen"
        )
    }

    func testTableGridImageIsReusedForEquivalentRenders() throws {
        let source = "Intro paragraph.\n\n\(table)\n\nAfter."
        let renderer = MarkdownAttributeRenderer()

        let first = renderer.render(source, width: 800, activeRanges: [NSRange(location: 0, length: 0)])
        let second = renderer.render(source, width: 800, activeRanges: [NSRange(location: 0, length: 0)])
        let firstImage = try XCTUnwrap(tableAttachments(in: first).first?.image)
        let secondImage = try XCTUnwrap(tableAttachments(in: second).first?.image)

        XCTAssertTrue(firstImage === secondImage)
    }

    func testTableGridImageCacheSeparatesContentWidth() throws {
        let source = "Intro paragraph.\n\n\(table)\n\nAfter."
        let renderer = MarkdownAttributeRenderer()

        let narrow = renderer.render(source, width: 500, activeRanges: [NSRange(location: 0, length: 0)])
        let wide = renderer.render(source, width: 800, activeRanges: [NSRange(location: 0, length: 0)])
        let narrowImage = try XCTUnwrap(tableAttachments(in: narrow).first?.image)
        let wideImage = try XCTUnwrap(tableAttachments(in: wide).first?.image)

        XCTAssertFalse(narrowImage === wideImage)
    }

    func testTableGridImageCacheReusesNearbyResizeWidths() throws {
        let source = "Intro paragraph.\n\n\(table)\n\nAfter."
        let renderer = MarkdownAttributeRenderer()

        let first = renderer.render(source, width: 800, activeRanges: [NSRange(location: 0, length: 0)])
        let second = renderer.render(source, width: 803, activeRanges: [NSRange(location: 0, length: 0)])
        let firstGrid = try XCTUnwrap(tableAttachments(in: first).first)
        let secondGrid = try XCTUnwrap(tableAttachments(in: second).first)
        let layout = try XCTUnwrap(secondGrid.tableLayout)
        let image = try XCTUnwrap(secondGrid.image)
        XCTAssertTrue(firstGrid.image === image)
        XCTAssertEqual(layout.totalWidth, image.size.width)
        XCTAssertEqual(layout.totalHeight, image.size.height)
        XCTAssertEqual(layout.columnWidths, firstGrid.tableLayout?.columnWidths)
        XCTAssertEqual(layout.rowHeights, firstGrid.tableLayout?.rowHeights)
    }

    func testNearbyCachedWidthStillHonorsTheRasterSizeCap() throws {
        let renderer = MarkdownAttributeRenderer()
        let source = "Intro.\n\n" + table
        // With the 8 pt column inset and 1 pt grid border, these target
        // widths share a cache bucket but only the first fits below 5000 pt.
        let valid = renderer.render(source, width: 5006, activeRanges: [])
        XCTAssertNotNil(tableAttachments(in: valid).first)
        let oversized = renderer.render(source, width: 5008, activeRanges: [])
        XCTAssertTrue(tableAttachments(in: oversized).isEmpty)
        let dataLocation = (source as NSString).range(of: "Alpha").location
        XCTAssertNotEqual(dataLocation, NSNotFound)
        if dataLocation != NSNotFound {
            let font = try XCTUnwrap(oversized.attribute(.font, at: dataLocation, effectiveRange: nil) as? NSFont)
            XCTAssertGreaterThan(font.pointSize, 1)
        }
    }

    func testRestrictedTableRowCoverageOnlyPlansTablesIntersectingTheWindow() {
        let source = """
        | A | B |
        | --- | --- |
        | 1 | 2 |

        Middle

        | C | D |
        | --- | --- |
        | 3 | 4 |
        """
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let ns = source as NSString
        let activeOutsideTables = [NSRange(location: ns.range(of: "Middle").location, length: 0)]
        let policy = MarkupVisibilityPolicy(activeRanges: activeOutsideTables)
        let restricted = ns.range(of: "| 3 | 4 |")

        let coverage = renderer.concealedTableRowCoverage(
            blocks: document.blocks,
            source: source,
            visibilityPolicy: policy,
            restrictedTo: restricted
        )

        XCTAssertFalse(coverage.carrierLocations.contains(ns.range(of: "| A | B |").location))
        XCTAssertTrue(coverage.carrierLocations.contains(ns.range(of: "| C | D |").location))
        XCTAssertTrue(coverage.coveredRowLocations.contains(restricted.location))
    }

    func testTablePlanningUsesParsedRowRunsInsteadOfPerRowTableScans() throws {
        let tableGrid = try readSourceFile("Sources/MarkdownRender/MarkdownAttributeRenderer+TableGrid.swift")
        let rowCoverage = try readSourceFile("Sources/MarkdownRender/MarkdownAttributeRenderer+TableRowCoverage.swift")

        XCTAssertTrue(tableGrid.contains("for run in tableRuns(in: blocks)"))
        XCTAssertTrue(tableGrid.contains("if let restrictedTo, !tableRun(run, intersects: restrictedTo)"))
        XCTAssertTrue(
            tableGrid
                .contains("private func tableRun(_ run: TableRun, intersects restrictedTo: NSRange) -> Bool")
        )
        XCTAssertTrue(rowCoverage.contains("for run in tableRuns(in: blocks)"))
        XCTAssertTrue(rowCoverage.contains("let blocksForConcealment = restrictedTo == nil"))
        XCTAssertTrue(
            rowCoverage
                .contains("sourceOrderedBlocks ?? MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)")
        )
        XCTAssertTrue(rowCoverage.contains("block.sourceRange.location > NSMaxRange(restrictedTo)"))
        XCTAssertFalse(tableGrid.contains("for header in blocks where header.kind == .tableHeaderRow"))
        XCTAssertFalse(tableGrid.contains("for separator in blocks where separator.kind == .tableSeparatorRow"))
        XCTAssertFalse(rowCoverage.contains("for block in blocks where isRowCoverageCandidate"))
    }

    func testTableRunsPreserveStandardAndHeaderlessTables() {
        let source = """
        | A | B |
        | --- | --- |
        | 1 | 2 |

        | --- | --- |
        | 3 | 4 |
        """
        let document = MarkdownAttributeRenderer().parse(source)
        let runs = MarkdownAttributeRenderer().tableRuns(in: document.blocks)

        XCTAssertEqual(runs.count, 2)
        XCTAssertFalse(runs[0].allowHeaderless)
        XCTAssertEqual(runs[0].rows.map(\.kind), [.tableHeaderRow, .tableSeparatorRow, .tableDataRow])
        XCTAssertTrue(runs[1].allowHeaderless)
        XCTAssertEqual(runs[1].rows.map(\.kind), [.tableSeparatorRow, .tableDataRow])
    }

    func testTableWithCaretInsideStaysRenderedAsGrid() {
        // Frozen-presentation: a caret inside the table does NOT reveal pipe
        // source. The grid attachment stays installed (editing happens in the
        // rendered cell), and the source bytes are untouched.
        let source = "Intro paragraph.\n\n\(table)\n\nAfter."
        let tableStart = (source as NSString).range(of: "| Name").location
        let rendered = MarkdownAttributeRenderer().render(
            source, width: 800, activeRanges: [NSRange(location: tableStart + 2, length: 0)]
        )
        XCTAssertFalse(tableAttachments(in: rendered).isEmpty)
        XCTAssertEqual(rendered.string, source)
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let url = root.appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testLargePastedTableRenderBenchmark() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1")
        let rows = (1...600).map { "| \($0) | first<br>第二行 | **Ready** |" }
        let source = (["Intro.", "", "| ID | Notes | Status |", "| --- | --- | --- |"] + rows).joined(separator: "\n")
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric()], options: options) {
            let rendered = MarkdownAttributeRenderer().render(
                source, width: 760, activeRanges: [NSRange(location: 0, length: 0)]
            )
            XCTAssertEqual(rendered.length, source.utf16.count)
        }
    }

    func testTallTablesKeepTheirGridAndConcealDeepRowsOnPartialRender() throws {
        let rows = (1...320).map { "| Row \($0) | `value\($0)` |" }
        for prefix in ["", "> > "] {
            let table = (["| Name | Score |", "| --- | --- |"] + rows).map { prefix + $0 }.joined(separator: "\n")
            let source = "Intro paragraph.\n\n" + table + "\n\nAfter."
            let renderer = MarkdownAttributeRenderer()
            let document = renderer.parse(source)
            let full = renderer.render(source, width: 620, activeRanges: [])
            let grid = try XCTUnwrap(tableAttachments(in: full).first)
            XCTAssertEqual(tableAttachments(in: full).count, 1)
            XCTAssertEqual(grid.tableLayout?.rowCount, 321)
            XCTAssertGreaterThan(grid.drawSize.height, 5_000)
            XCTAssertNil(grid.image, "no full-height bitmap")
            XCTAssertEqual(full.string, source)

            let line = (source as NSString).range(of: prefix + "| Row 249 | `value249` |")
            let restricted = renderer.render(document: document, width: 620, activeRanges: [], restrictedTo: line)
            let value = (source as NSString).range(of: "value249").location
            for styled in [full, restricted] {
                let paragraph = try XCTUnwrap(styled.attribute(
                    .paragraphStyle,
                    at: value,
                    effectiveRange: nil
                ) as? NSParagraphStyle)
                XCTAssertEqual(paragraph.maximumLineHeight, 0.01)
                XCTAssertNil(styled.attribute(.hiMarkdownInlineCode, at: value, effectiveRange: nil))
            }
        }
    }

    func testCaretAtTableTrailingBoundaryKeepsTheGrid() {
        // A document that is only a table, caret at the very end (the table's
        // trailing boundary). That boundary is shared with whatever would follow
        // the block, so a caret there is treated as OUTSIDE the table — the grid
        // stays rendered rather than reverting to pipe source. (Clicking the gap
        // below a table no longer flips it back to source; to edit, the caret
        // must land strictly inside, or a cell is opened in place.)
        let rendered = MarkdownAttributeRenderer().render(
            table, width: 800, activeRanges: [NSRange(location: (table as NSString).length, length: 0)]
        )
        XCTAssertFalse(tableAttachments(in: rendered).isEmpty)
    }

    func testHeaderlessTableIsFrozenLikeAHeadedTable() {
        // A headerless table is frozen-presentation just like a headed one: the
        // grid stays installed whether the caret is inside or outside it, and the
        // source bytes are untouched in both states.
        let headerless = "|---|---|\n| a | b |\n| c | d |"
        let caretOutside = MarkdownAttributeRenderer().render(
            headerless, width: 800, activeRanges: [NSRange(location: (headerless as NSString).length, length: 0)]
        )
        XCTAssertFalse(tableAttachments(in: caretOutside).isEmpty, "caret outside a headerless table keeps its grid")
        XCTAssertEqual(caretOutside.string, headerless)

        let caretInside = MarkdownAttributeRenderer().render(
            headerless, width: 800, activeRanges: [NSRange(location: 2, length: 0)]
        )
        XCTAssertFalse(
            tableAttachments(in: caretInside).isEmpty,
            "caret inside a headerless table does NOT reveal pipe source — it stays frozen"
        )
        XCTAssertEqual(caretInside.string, headerless, "source fidelity preserved")
    }

    func testHeaderlessGridImageDrawsNoHeaderBand() throws {
        // A headerless grid draws data rows only — no shaded header band. With a
        // distinctive red header fill, the top of a headerless raster must NOT be
        // red (contrast with `testTableRasterRendersHeaderRowAtTopUpright`, which
        // paints the header at the top for a headed grid).
        let cell: (String) -> NSAttributedString = {
            NSAttributedString(
                string: $0,
                attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black]
            )
        }
        let rows = [[cell("first")], [cell("second")]]
        let style = MarkdownTableImageRenderer.Style(gridColor: .black, headerFill: .red, zebraFill: .clear)
        guard let image = MarkdownTableImageRenderer.image(
                  rows: rows, alignments: [.left], style: style, targetWidth: 160, scale: 2, hasHeader: false
              ),
              let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else {
            throw XCTSkip("raster unavailable in this environment")
        }
        let topRed = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 8)?.redComponent ?? 0
        XCTAssertLessThan(topRed, 0.5, "a headerless grid draws no header band, so the top row is not header-filled")
    }
}
