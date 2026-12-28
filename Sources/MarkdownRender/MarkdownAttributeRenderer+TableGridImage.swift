import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Renders the header + data rows (the separator row at index 1 is dropped)
    /// to a grid image styled for the current code/appearance theme. When
    /// `isHeaderless`, the synthesized empty header (`cells[0]`) is dropped too:
    /// the grid draws data rows only, with no header band.
    func tableGridImage(
        cells: [[String]],
        alignments: [MarkdownColumnAlignment],
        contentWidth: CGFloat = 660,
        isHeaderless: Bool = false
    ) -> PlatformImage? {
        tableGridContent(
            cells: cells,
            alignments: alignments,
            contentWidth: contentWidth,
            isHeaderless: isHeaderless,
            allowsTallGrid: false
        )?.image
    }

    internal func tableGridContent(
        cells: [[String]],
        alignments: [MarkdownColumnAlignment],
        contentWidth: CGFloat,
        isHeaderless: Bool,
        allowsTallGrid: Bool = true
    ) -> MarkdownTableGridContent? {
        guard cells.count >= 2 else { return nil }
        let key = MarkdownTableGridImageCache.Key(
            cells: cells,
            alignments: alignments,
            contentWidth: contentWidth,
            scaleMultiplier: settings.imageRasterScaleMultiplier,
            isHeaderless: isHeaderless,
            mathDefinitions: cellMathDefinitions(cells.joined().joined(separator: " ")),
            footnoteNumbers: cells.joined().contains { $0.contains("[^") } ? footnotes?.numbers : nil
        )
        if let cached = tableGridImageCache.raster(for: key), let layout = cached.layout,
           cached.width == key.rasterWidth || canRenderTableGrid(
               cells: cells,
               alignments: alignments,
               contentWidth: contentWidth,
               isHeaderless: isHeaderless,
               allowsTallGrid: false
           ) {
            return .raster(cached.image, layout, drawing: cached.drawing)
        }
        if allowsTallGrid, let cached = tableGridImageCache.tallDrawing(for: key) { return .drawing(cached) }
        guard allowsTallGrid || MarkdownTableGridLayout.canFitRows(cells.count - (isHeaderless ? 2 : 1))
        else { return nil }

        let sourceRows = tableDisplayRows(cells, isHeaderless: isHeaderless)
        guard !sourceRows.isEmpty else { return nil }
        let hasMath = containsInlineMath(sourceRows)
        // Before typesetting math, rule out widths (or raster heights) that
        // cannot be laid out even with the formulas shown as code text.
        if hasMath, !canRenderTableGrid(
            cells: cells,
            alignments: alignments,
            contentWidth: contentWidth,
            isHeaderless: isHeaderless,
            allowsTallGrid: allowsTallGrid
        ) { return nil }
        let rows = styledTableGridRows(sourceRows, isHeaderless: isHeaderless, renderMath: true)
        let style = MarkdownTableImageRenderer.Style(
            gridColor: tableGridLineColor(), headerFill: tableHeaderFillColor(),
            zebraFill: settings.palette.tableStripeFill
        )
        guard let drawing = MarkdownTableDrawing(
            rows: rows,
            alignments: alignments,
            style: style,
            targetWidth: key.rasterWidth,
            hasHeader: !isHeaderless,
            allowsTallGrid: allowsTallGrid
        ) else { return nil }
        // A grid that is drawn smaller to fit its place gets the pixels of that
        // place, so that its text stays sharp.
        let scale = key.scale * min(1, max(1, key.rasterWidth) / drawing.size.width)
        // Zoom can multiply the bitmap's area even when the grid fits in
        // points. Keep editor grid bitmaps below 64 MiB of RGBA pixel data.
        let rasterPixels = drawing.size.width * drawing.size.height * scale * scale
        if (!allowsTallGrid || rasterPixels <= 16_777_216),
           let image = MarkdownTableImageRenderer.image(of: drawing, scale: scale) {
            tableGridImageCache.insert(image, for: key, drawing: drawing)
            return .raster(image, drawing.layout, drawing: drawing)
        }
        guard allowsTallGrid else { return nil }
        tableGridImageCache.insertTallDrawing(drawing, for: key)
        return .drawing(drawing)
    }

    /// The coverage-only pass decides whether rows stay concealed without
    /// allocating a bitmap. Use the same width and size rules as the carrier.
    func canRenderTableGrid(
        cells: [[String]],
        alignments: [MarkdownColumnAlignment],
        contentWidth: CGFloat,
        isHeaderless: Bool = false,
        allowsTallGrid: Bool = true
    ) -> Bool {
        guard cells.count >= 2 else { return false }
        let sourceRows = tableDisplayRows(cells, isHeaderless: isHeaderless)
        guard !sourceRows.isEmpty else { return false }
        let textRows = styledTableGridRows(sourceRows, isHeaderless: isHeaderless, renderMath: false)
            .map { $0.map(\.text) }
        guard let layout = MarkdownTableGridLayout.measure(
            rows: textRows,
            targetWidth: contentWidth,
            allowsTallGrid: allowsTallGrid
        ) else { return false }
        // Only dimensions near an actual size limit can change the decision
        // when the inline math is typeset.
        guard layout.totalWidth > 3800 || (!allowsTallGrid && layout.totalHeight > 3800),
              containsInlineMath(sourceRows) else { return true }
        let mathRows = styledTableGridRows(sourceRows, isHeaderless: isHeaderless, renderMath: true)
            .map { $0.map(\.text) }
        return MarkdownTableGridLayout.measure(
            rows: mathRows,
            targetWidth: contentWidth,
            allowsTallGrid: allowsTallGrid
        ) != nil
    }

    private func containsInlineMath(_ rows: [[String]]) -> Bool {
        syntaxOptions.inlineMath && rows.contains { row in row.contains { $0.utf8.contains(UInt8(ascii: "$")) } }
    }

    private func tableDisplayRows(_ cells: [[String]], isHeaderless: Bool) -> [[String]] {
        guard isHeaderless else { return [cells[0]] + cells.dropFirst(2) }
        var rows = Array(cells.dropFirst(2))
        // The delimiter declares editable columns even when every data row is ragged.
        if let first = rows.first, first.count < cells[1].count {
            rows[0].append(contentsOf: repeatElement("", count: cells[1].count - first.count))
        }
        return rows
    }

    private func styledTableGridRows(
        _ rows: [[String]],
        isHeaderless: Bool,
        renderMath: Bool
    ) -> [[MarkdownTableCellPresentation]] {
        rows.enumerated().map { index, row in
            (row.isEmpty ? [""] : row).map { cell in
                // A zero-width space gives an emptied row its normal text height.
                tableCellPresentation(
                    cell.isEmpty ? "\u{200B}" : cell,
                    isHeader: !isHeaderless && index == 0,
                    renderMath: renderMath
                )
            }
        }
    }

    /// Lays out one table cell's text with its inline markdown rendered (bold,
    /// italic, code, strikethrough, links, highlight, inline math, sub/superscript,
    /// underline) and those constructs' markup delimiters collapsed to near-zero
    /// width, so a cell reads as formatted content rather than raw `**…**`. A span
    /// kind the grid does not style keeps its delimiters visible rather than
    /// silently dropping them, so e.g. an unsupported construct shows its literal
    /// source instead of misleading bare text. Uses inline-only parsing so cell
    /// text is never mis-read as a block (a `- x` or `# x` cell stays literal).
    /// `renderMath` typesets `$…$` cells to an inline math image (matching how the
    /// main editor conceals inline math), used by the raster and hit-test paths so
    /// the drawn grid and click geometry agree. The cheap cap-check measure leaves
    /// it off (default): typesetting every table's math on every render would be
    /// wasteful, and a near-cap table's math width can't realistically flip the
    /// generous size cap.
    func styledTableCell(_ sourceText: String, isHeader: Bool, renderMath: Bool = false) -> NSAttributedString {
        tableCellPresentation(sourceText, isHeader: isHeader, renderMath: renderMath).text
    }

    /// Styles an editable cell without changing its UTF-16 positions.
    internal func styledTableCellDraft(
        _ draft: String, isHeader: Bool, syntax: MarkdownTableDraftSyntax, revealedSpans: Set<Int>, scale: CGFloat
    ) -> NSAttributedString {
        tableCellPresentation(
            draft,
            isHeader: isHeader,
            renderMath: false,
            draft: (syntax, revealedSpans),
            scale: scale
        ).text
    }

    private func tableCellPresentation(
        _ sourceText: String, isHeader: Bool, renderMath: Bool,
        draft: (syntax: MarkdownTableDraftSyntax, revealedSpans: Set<Int>)? = nil, scale: CGFloat = 1
    ) -> MarkdownTableCellPresentation {
        // Render the cell with its `\|` / `\\` escapes resolved so the grid shows
        // a literal `|` rather than the source backslash. Inline parsing then runs
        // over the same display text the in-place editor presents.
        let text = draft == nil ? MarkdownTableModel.displayText(forSourceCell: sourceText) : sourceText
        let size = CGFloat(settings.bodyFontSize) * scale
        let baseFont = bodyFont(ofSize: size, weight: isHeader ? .semibold : .regular)
        // Use the theme palette's concrete colors, not dynamic system colors:
        // the grid image is rasterized offscreen against the system appearance,
        // so a forced-light theme on a dark system (or vice versa) would
        // otherwise draw the wrong-contrast text and vanish.
        let result = NSMutableAttributedString(
            string: text,
            attributes: [.font: baseFont, .foregroundColor: settings.palette.color(.text)]
        )
        let length = (text as NSString).length
        func inBounds(_ r: NSRange) -> Bool { r.location != NSNotFound && r.length > 0 && NSMaxRange(r) <= length }

        let smallSize = max(1, size - 3 * scale)
        // Inline-math spans to replace with a typeset image after styling. Held
        // until the styling pass completes, then spliced back-to-front so each
        // replacement leaves the earlier (lower-location) ranges valid.
        var replacements: [(range: NSRange, value: NSAttributedString)] = []
        let spans = draft?.syntax.spans ?? parser.parseAllInlineSpans(text)
        for index in Self.cellStylingOrder(of: spans) {
            let span = spans[index]
            if draft == nil, span.kind == .hardLineBreak, inBounds(span.sourceRange),
               (text as NSString).character(at: span.sourceRange.location) == 0x3C {
                let attributes = result.attributes(at: span.sourceRange.location, effectiveRange: nil)
                replacements.append((span.sourceRange, NSAttributedString(string: "\n", attributes: attributes)))
                continue
            }
            let content = span.contentRange
            // Only conceal the markup delimiters for span kinds the grid styles;
            // an unstyled kind keeps its delimiters so the cell shows literal
            // source rather than bare, misleading text (e.g. `$x^2$` not `x^2`).
            var styled = true
            var target: NSRange?
            if inBounds(content) {
                switch span.kind {
                case .strong, .strongEmphasis:
                    applyFontTrait(.bold, in: result, range: content)
                    if case .strongEmphasis = span.kind {
                        applyFontTrait(.italic, in: result, range: content)
                    }
                case .emphasis:
                    applyFontTrait(.italic, in: result, range: content)
                case .code:
                    result.addAttribute(.font, value: codeFont(ofSize: size - 1.5 * scale), range: content)
                case .strikethrough:
                    result.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: content)
                case .link, .image:
                    result.addAttribute(.foregroundColor, value: settings.palette.color(.link), range: content)
                case .wikilink:
                    result.addAttribute(.foregroundColor, value: settings.palette.color(.link), range: content)
                    let start = NSMaxRange(span.openingMarkupRange)
                    target = NSRange(location: start, length: content.location - start)
                case .hashtag:
                    result.addAttribute(.foregroundColor, value: settings.palette.color(.accent), range: content)
                case .emoji(let name):
                    guard draft == nil, let emoji = EmojiShortcodes.emoji(for: name.lowercased()) else { continue }
                    let attributes = result.attributes(at: span.sourceRange.location, effectiveRange: nil)
                    replacements.append((span.sourceRange, NSAttributedString(string: emoji, attributes: attributes)))
                    continue
                case .highlight, .htmlInlineTag(tag: "mark"):
                    result.addAttributes([.backgroundColor: highlightBackgroundColor()], range: content)
                case .inlineMath:
                    if renderMath, syntaxOptions.inlineMath, inBounds(span.sourceRange),
                       let image = inlineMathCellImage(latexRange: content, in: text) {
                        replacements.append((span.sourceRange, image))
                        continue // the whole `$…$` range is replaced; nothing to conceal
                    }
                    result.addAttributes([
                        .font: codeFont(ofSize: size - 1.5 * scale),
                        .foregroundColor: settings.palette.color(.codeText)
                    ], range: content)
                case .htmlInlineTag(tag: "kbd"), .htmlInlineTag(tag: "samp"):
                    result.addAttributes([
                        .font: codeFont(ofSize: size - 1.5 * scale),
                        .foregroundColor: settings.palette.color(.codeText)
                    ], range: content)
                case .subscriptText, .htmlInlineTag(tag: "sub"):
                    result.addAttributes(
                        [.font: bodyFont(ofSize: smallSize, weight: isHeader ? .semibold : .regular),
                         .baselineOffset: -3 * scale],
                        range: content
                    )
                case .footnoteReference(let label):
                    if draft == nil, let number = footnotes?.numbers[label] {
                        let text = NSMutableAttributedString(
                            attributedString: footnoteNumber(number, besideTextOfSize: size)
                        )
                        text.addAttribute(
                            .baselineOffset, value: footnoteNumberRise(besideTextOfSize: size),
                            range: NSRange(location: 0, length: text.length)
                        )
                        replacements.append((span.sourceRange, text))
                        continue
                    }
                    result.addAttributes([
                        .font: bodyFont(ofSize: smallSize, weight: .regular), .baselineOffset: 4 * scale,
                        .foregroundColor: settings.palette.color(.link)
                    ], range: content)
                case .superscriptText, .htmlInlineTag(tag: "sup"):
                    result.addAttributes(
                        [.font: bodyFont(ofSize: smallSize, weight: isHeader ? .semibold : .regular),
                         .baselineOffset: 4 * scale],
                        range: content
                    )
                case .escape:
                    // Pipe escapes were resolved by the table model already.
                    styled = (text as NSString).character(at: content.location) != 0x7C
                case .htmlUnderline, .htmlInlineTag(tag: "ins"):
                    result.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: content)
                default:
                    styled = false
                }
            } else {
                styled = false
            }
            guard styled else { continue }
            let markup = [span.openingMarkupRange, target, span.closingMarkupRange].compactMap { $0 }.filter(inBounds)
            if let draft, span.kind == .inlineMath || draft.revealedSpans.contains(index) { continue }
            var concealed: [NSAttributedString.Key: Any] = [
                .font: PlatformFont.systemFont(ofSize: Self.concealedMarkupFontSize * scale),
                .foregroundColor: PlatformColor.clear
            ]
            if draft != nil { concealed[.hiMarkdownTableDraftDelimiter] = true }
            for range in markup { result.addAttributes(concealed, range: range) }
        }
        if draft != nil { return MarkdownTableCellPresentation(text: result) }
        let sortedReplacements = replacements.sorted { $0.range.location < $1.range.location }
        for replacement in sortedReplacements.reversed() {
            result.replaceCharacters(in: replacement.range, with: replacement.value)
        }
        let renderedEdits = sortedReplacements.map {
            MarkdownTableCellPresentation.Replacement(range: $0.range, length: $0.value.length)
        }
        let draftEdits = parser.inlineHTMLBreakReplacements(in: text, spans: spans).map {
            MarkdownTableCellPresentation.Replacement(range: $0.range, length: $0.replacement.utf16.count)
        }
        return MarkdownTableCellPresentation(text: result, renderedEdits: renderedEdits, draftEdits: draftEdits)
    }

    /// Emphasis comes last, so that it adds to the fonts of the spans inside it.
    private static func cellStylingOrder(of spans: [MarkdownSpan]) -> [Int] {
        let isEmphasis = spans.map { span in
            switch span.kind {
            case .strong, .emphasis, .strongEmphasis: true
            default: false
            }
        }
        return spans.indices.filter { !isEmphasis[$0] } + spans.indices.filter { isEmphasis[$0] }
    }

    /// A one-character attributed string carrying the typeset inline-math image
    /// for `$…$`, or nil when the expression can't be rendered (off main thread,
    /// or MathJax produced no image). The cell raster draws this attachment
    /// offscreen — a real `NSTextAttachment` is safe here because this is a
    /// standalone `draw(with:)`, not the live TextKit 2 storage.
    private func inlineMathCellImage(latexRange: NSRange, in text: String) -> NSAttributedString? {
        let latex = (text as NSString).substring(with: latexRange)
        guard !latex.isEmpty else { return nil }
        let attachment = MarkdownInlineMathAttachment(
            latex: latex,
            definitions: cellMathDefinitions(latex),
            pointSize: CGFloat(settings.bodyFontSize),
            color: settings.palette.color(.text)
        )
        guard attachment.image != nil else { return nil }
        return NSAttributedString(attachment: attachment)
    }

    /// `forCells(ofTableAt:)` has put the definitions in the order of the table.
    private func cellMathDefinitions(_ text: String) -> [String] {
        mathDefinitions?.formulas(for: text, at: .max) ?? []
    }

    func blockImageDrawSize(image: PlatformImage, maxWidth: CGFloat) -> CGSize {
        blockImageDrawSize(size: image.size, maxWidth: maxWidth)
    }

    func blockImageDrawSize(size: CGSize, maxWidth: CGFloat) -> CGSize {
        // Respect `maxWidth` as a hard cap so a block (table / math / image) in a
        // column narrower than 120pt scales DOWN to fit instead of overflowing
        // and clipping; only guard against a zero/negative width. The scale is
        // capped at 1, so a small image is never upscaled.
        let available = max(1, maxWidth)
        let scale = min(1, available / max(1, size.width))
        return CGSize(width: min(available, ceil(size.width * scale)), height: ceil(size.height * scale))
    }

    private func applyFontTrait(
        _ traits: PlatformFontTraits,
        in attributed: NSMutableAttributedString,
        range: NSRange
    ) {
        attributed.enumerateAttribute(.font, in: range) { value, subRange, _ in
            let font = (value as? PlatformFont) ?? bodyFont(ofSize: CGFloat(settings.bodyFontSize))
            attributed.addAttribute(.font, value: font.applying(traits), range: subRange)
        }
        if traits.contains(.italic) { SyntheticItalic.apply(to: attributed, range: range) }
    }

    // Concrete palette-derived colors (not appearance-dynamic): the grid image
    // is rasterized offscreen against the system appearance, so dynamic colors
    // would resolve to the wrong side for a forced-light/dark theme.
    func tableGridLineColor() -> PlatformColor {
        settings.palette.color(.secondaryText).withAlphaComponent(0.3)
    }

    private func tableHeaderFillColor() -> PlatformColor {
        // The code surface reads as a subtle header shade in every theme
        // (light grey on Daylight, dark on Midnight).
        settings.palette.color(.codeBackground)
    }
}
