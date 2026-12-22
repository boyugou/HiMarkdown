import AppKit

/// Converts Hi Markdown source to RTF by walking the parsed block model
/// (`MarkdownParser`) directly and emitting RTF control words, rather than
/// serializing the editor's `NSAttributedString`. The editor draws list
/// bullets, tables, and other structure as custom overlay glyphs (not real
/// text attachments), so an attributed-string round-trip loses them; emitting
/// from the block model preserves list, table, and heading structure.
///
/// The output is a self-contained RTF document: a `{\rtf1 …}` group with a
/// font table (proportional body + monospace code), a color table whose entries
/// are resolved against the light appearance, and one group of paragraphs and
/// inline runs per block. RTF is a 7-bit ASCII format, so every non-ASCII
/// scalar is emitted as a `\uN?` control word (see `escapeText`); the returned
/// `Data` is the UTF-8 (here, ASCII) bytes of that string.
enum MarkdownRTFExporter {
    /// Body font size in RTF half-points (`\fsN`); 24 half-points = 12pt.
    static let bodyHalfPoints = 24
    /// Caps recursive nesting (blockquote/alert/list bodies re-enter the block
    /// walk) so a pathological `> > > …` cannot overflow the stack.
    static let maxNestingDepth = 100

    /// Walks the parsed block model and returns RTF data. Returns `nil` if the
    /// source is empty. `width` is accepted for call-site compatibility; RTF
    /// reflows to the destination document, so it does not affect the output.
    static func rtfData(
        from source: String,
        width: CGFloat = 720,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> Data? {
        guard !source.isEmpty else { return nil }
        let rtf = NSAppearance.performAsLightDrawingAppearance {
            Renderer(source: source, syntaxOptions: syntaxOptions).document()
        }
        return Data(rtf.utf8)
    }

    /// RTFD is a package format that can embed file attachments; this editor
    /// has no attachment content to embed, so the RTFD payload is identical to
    /// the plain RTF document. No export command targets RTFD yet — the export
    /// menu uses `rtfData` — so this is currently exercised only by tests; it is
    /// kept as the entry point a future RTFD export would call. Returns `nil` if
    /// the source is empty.
    static func rtfdData(
        from source: String,
        width: CGFloat = 720,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> Data? {
        rtfData(from: source, width: width, syntaxOptions: syntaxOptions)
    }

    // MARK: - Color table

    /// A concrete sRGB color recorded in the document `\colortbl`. Colors are
    /// resolved against the light appearance at build time so the document
    /// reads correctly when pasted into a light host document.
    struct RTFColor: Hashable {
        let red: Int
        let green: Int
        let blue: Int

        init(_ color: NSColor) {
            let rgb = color.usingColorSpace(.sRGB) ?? color
            red = RTFColor.channel(rgb.redComponent)
            green = RTFColor.channel(rgb.greenComponent)
            blue = RTFColor.channel(rgb.blueComponent)
        }

        private static func channel(_ component: CGFloat) -> Int {
            Int((max(0, min(1, component)) * 255).rounded())
        }
    }

    // MARK: - Renderer

    /// Holds the parse, the source as `NSString` (for `NSRange` slicing), and
    /// the accumulating color table, and produces the final RTF document via
    /// the block/inline walkers in the `+Blocks` and `+Runs` files.
    final class Renderer {
        let nsSource: NSString
        let syntaxOptions: MarkdownSyntaxOptions
        let parsed: ParsedMarkdown
        let blocks: [MarkdownBlock]
        let spans: [MarkdownSpan]

        /// Labels with a matching `[^label]: …` definition, so a `[^label]`
        /// reference renders as a superscript marker rather than literal text.
        let definedFootnoteLabels: Set<String>

        /// Color table being built. Index 0 is the RTF "auto" sentinel (emitted
        /// as an empty `\colortbl` entry); concrete colors start at index 1.
        private var colorTable: [RTFColor] = []
        private var colorIndexByColor: [RTFColor: Int] = [:]

        /// Footnote bodies collected while walking, keyed in encounter order so
        /// the trailing notes section lists them once each.
        var footnotes: [(label: String, body: String)] = []
        /// 1-based numbers in first-REFERENCE order, matching DOCX so the
        /// same document numbers its notes identically in both formats.
        var footnoteNumbers: [String: Int] = [:]

        func footnoteNumberText(for label: String) -> String {
            if let existing = footnoteNumbers[label] { return String(existing) }
            let number = footnoteNumbers.count + 1
            footnoteNumbers[label] = number
            return String(number)
        }

        init(source: String, syntaxOptions: MarkdownSyntaxOptions) {
            self.nsSource = source as NSString
            self.syntaxOptions = syntaxOptions
            let parser = MarkdownParser(syntaxOptions: syntaxOptions)
            let parsed = parser.parse(source)
            self.parsed = parsed
            self.blocks = parsed.blocks.sorted { $0.sourceRange.location < $1.sourceRange.location }
            self.spans = parsed.spans.sorted { $0.sourceRange.location < $1.sourceRange.location }
            self.definedFootnoteLabels = Set(parsed.blocks.compactMap { block -> String? in
                guard case .footnoteDefinition = block.kind else { return nil }
                return MarkdownRTFExporter.footnoteLabel(block: block, in: source as NSString)
            })
        }

        /// Reserves a color-table slot for `color`, returning its 1-based RTF
        /// index. Identical colors share a slot.
        func colorIndex(for color: NSColor) -> Int {
            let key = RTFColor(color)
            if let existing = colorIndexByColor[key] { return existing }
            colorTable.append(key)
            let index = colorTable.count
            colorIndexByColor[key] = index
            return index
        }

        // MARK: Document assembly

        /// Builds the body first (which populates the color table on demand),
        /// then prepends the RTF header, font table, and color table.
        func document() -> String {
            // Reserve the body text color first so it is index 1 in the table.
            // RTF carries fixed colors and is typically pasted into a light host
            // document, so body text must be the light-appearance label color
            // (near-black), not whatever the host defaults to.
            let bodyColorIndex = colorIndex(for: NSColor.labelColor)
            let body = renderBody()
            var output = "{\\rtf1\\ansi\\ansicpg1252\\deff0"
            output += fontTable()
            output += colorTableString()
            output += "\n\\fs\(MarkdownRTFExporter.bodyHalfPoints)\\f0\\cf\(bodyColorIndex) "
            let fullRange = NSRange(location: 0, length: nsSource.length)
            output += MarkdownWritingDirection.containsRightToLeftText(nsSource, in: fullRange)
                ? MarkdownRTFExporter.applyingWritingDirection(to: body)
                : body
            output += "}"
            return output
        }

        /// `\f0` proportional body, `\f1` monospace for code/math.
        private func fontTable() -> String {
            "{\\fonttbl{\\f0\\fswiss Helvetica;}{\\f1\\fmodern Menlo;}}"
        }

        /// Index 0 is reserved as the RTF "auto" color (empty entry); concrete
        /// colors follow in reservation order. Each entry ends with `;`.
        private func colorTableString() -> String {
            var table = "{\\colortbl;"
            for color in colorTable {
                table += "\\red\(color.red)\\green\(color.green)\\blue\(color.blue);"
            }
            table += "}"
            return table
        }
    }
}
