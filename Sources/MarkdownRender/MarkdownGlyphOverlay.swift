import MarkdownCore
import PlatformKit

/// Payloads for glyphs drawn manually in `MarkdownTextView.draw(_:)` over
/// concealed source markup.
///
/// Why manual drawing rather than `NSTextAttachment`: the editor's
/// `NSTextContentStorage` (TextKit 2) silently drops any `.attachment`
/// attribute whose carrier character is not the attachment character
/// `U+FFFC`. The source-fidelity invariant forbids inserting `U+FFFC` (the
/// text storage must equal the bytes on disk), so attachments on the literal
/// markup characters (`-`, `[`, `|`, `$`, …) never survive into the layout
/// store and never render. Custom attributes are not stripped, so each
/// rendered-glyph feature instead tags the carrier character with one of
/// these attributes, conceals the literal markup (clear foreground), and the
/// text view paints the glyph at the carrier's laid-out rect.
///
/// Space reservation:
/// - In-place markers (bullet, checkbox) keep the literal marker's own width
///   and line height — the glyph paints over the marker's rect.
/// - Block images (table, block math, mermaid) reserve height by setting a
///   tall clear font on the carrier character (mirrors the image-preview
///   mechanism) and collapse the remaining source lines to ~0 height.
/// - Inline images (inline math, emoji, alert icon) reserve their rendered
///   width via `.kern` on the carrier character and collapse the remaining
///   markup characters to zero width.

/// A depth-styled list bullet drawn in place of a `-`/`*`/`+` marker.
public final class MarkdownBulletGlyph: NSObject {
    public let depth: Int
    public let color: PlatformColor
    public init(depth: Int, color: PlatformColor) {
        self.depth = depth
        self.color = color
    }
}

/// A checkbox glyph drawn in place of a `[ ]` / `[x]` task marker.
public final class MarkdownCheckboxGlyph: NSObject {
    public let isChecked: Bool
    public let color: PlatformColor
    public init(isChecked: Bool, color: PlatformColor) {
        self.isChecked = isChecked
        self.color = color
    }
}

/// A block-level rendered image (table grid, block math, mermaid diagram)
/// drawn at the carrier line. `drawSize` is the scaled image size; the line
/// reserves that height. `alignment` places it within the text column (tables
/// left, math/diagrams centered). `equationNumber`, when set,
/// draws a right-aligned `(n)` label beside centered block math.
public enum MarkdownBlockImageAlignment {
    case leading
    case center
}

public final class MarkdownBlockImageGlyph: NSObject {
    /// Parsed cell values from the same table that produced the raster. The
    /// carrier's storage range supplies its current position in the document.
    public struct TableCells {
        let rows: [[String]]
        let alignments: [MarkdownColumnAlignment]
        public let isHeaderless: Bool

        public func sourceText(row: Int, column: Int) -> String? {
            guard rows.indices.contains(row), column >= 0 else { return nil }
            let cells = rows[row]
            return cells.indices.contains(column) ? cells[column] : ""
        }

        public func containsSourceCell(row: Int, column: Int) -> Bool {
            rows.indices.contains(row) && rows[row].indices.contains(column)
        }

        public func alignment(at column: Int) -> MarkdownColumnAlignment {
            alignments.indices.contains(column) ? alignments[column] : .none
        }
    }

    /// Nil for a table that is drawn from its cells.
    private let artwork: MarkdownGlyphArtwork?
    private let tableDrawing: MarkdownTableDrawing?
    public let drawSize: CGSize
    public let alignment: MarkdownBlockImageAlignment
    public let equationNumber: Int?
    public let equationNumberColor: PlatformColor?
    /// True for a frozen block edited only by clicking (a table grid): the caret
    /// steps over the whole block in one arrow press and never rests on its tall
    /// carrier line. False for blocks whose source the caret reveals for editing
    /// (math, mermaid), which the caret enters normally.
    public let caretSkipsBlock: Bool
    /// Native geometry of a drawn grid, including grids inside block quotes.
    public let tableLayout: MarkdownTableGridLayout?
    public let isHeaderlessTable: Bool
    /// Editable cell data on platforms that provide an in-place cell editor.
    public let tableCells: TableCells?

    public convenience init(
        image: PlatformImage,
        drawSize: CGSize,
        alignment: MarkdownBlockImageAlignment = .leading,
        equationNumber: Int? = nil,
        equationNumberColor: PlatformColor? = nil,
        caretSkipsBlock: Bool = false,
        tableLayout: MarkdownTableGridLayout? = nil
    ) {
        self.init(
            artwork: .image(image),
            drawSize: drawSize,
            alignment: alignment,
            equationNumber: equationNumber,
            equationNumberColor: equationNumberColor,
            caretSkipsBlock: caretSkipsBlock,
            tableLayout: tableLayout,
            tableCells: nil
        )
    }

    convenience init(formula: MathFormula, drawSize: CGSize, equationNumber: Int?, equationNumberColor: PlatformColor) {
        self.init(
            artwork: .formula(formula),
            drawSize: drawSize,
            alignment: .center,
            equationNumber: equationNumber,
            equationNumberColor: equationNumberColor,
            caretSkipsBlock: false,
            tableLayout: nil,
            tableCells: nil
        )
    }

    convenience init(table: MarkdownTableGridContent, drawSize: CGSize, cells: TableCells?) {
        self.init(
            artwork: table.image.map(MarkdownGlyphArtwork.image),
            drawSize: drawSize,
            caretSkipsBlock: true,
            tableLayout: table.layout,
            tableCells: cells,
            tableDrawing: table.cellDrawing
        )
    }

    init(
        artwork: MarkdownGlyphArtwork?,
        drawSize: CGSize,
        alignment: MarkdownBlockImageAlignment = .leading,
        equationNumber: Int? = nil,
        equationNumberColor: PlatformColor? = nil,
        caretSkipsBlock: Bool,
        tableLayout: MarkdownTableGridLayout?,
        tableCells: TableCells?,
        tableDrawing: MarkdownTableDrawing? = nil
    ) {
        self.artwork = artwork
        self.tableDrawing = tableDrawing
        self.drawSize = drawSize
        self.alignment = alignment
        self.equationNumber = equationNumber
        self.equationNumberColor = equationNumberColor
        self.caretSkipsBlock = caretSkipsBlock
        self.tableLayout = tableLayout
        self.tableCells = tableCells
        self.isHeaderlessTable = tableCells?.isHeaderless ?? false
    }

    /// The image, for a block that has one.
    public var image: PlatformImage? {
        if case let .image(image) = artwork { image } else { nil }
    }

    /// The insertion boundary in the cell's editable Markdown at the point
    /// the user touched in the rendered grid.
    public func tableCellEditingOffset(at point: CGPoint, in rect: CGRect, row: Int, column: Int) -> Int? {
        guard let tableDrawing, !rect.isEmpty, rect.contains(point) else { return nil }
        let native = CGPoint(
            x: (point.x - rect.minX) * tableDrawing.size.width / rect.width,
            y: (point.y - rect.minY) * tableDrawing.size.height / rect.height
        )
        return tableDrawing.editingCaretOffset(at: native, row: row, column: column)
    }

    /// Draws image-backed blocks and viewport-sized slices of tall grids in the
    /// same flipped coordinate space as their editor hit targets.
    public func draw(in rect: CGRect, clippedTo dirtyRect: CGRect) {
        let visible = rect.intersection(dirtyRect)
        guard !visible.isEmpty else { return }
        if let artwork {
            artwork.draw(in: rect)
            return
        }
        #if canImport(AppKit)
        let context = NSGraphicsContext.current?.cgContext
        #else
        let context = UIGraphicsGetCurrentContext()
        #endif
        guard let drawing = tableDrawing, let context else { return }
        let scaleX = rect.width / drawing.size.width
        let scaleY = rect.height / drawing.size.height
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: visible)
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: scaleX, y: scaleY)
        let clip = CGRect(
            x: (visible.minX - rect.minX) / scaleX,
            y: (visible.minY - rect.minY) / scaleY,
            width: visible.width / scaleX,
            height: visible.height / scaleY
        )
        drawing.draw(clip: clip, pixelScale: max(1, hypot(context.ctm.a, context.ctm.b)))
    }
}

/// An inline rendered image (inline math, emoji, alert icon) drawn at the
/// carrier character's rect. `baselineOffset` shifts the image vertically so
/// its content sits on the text baseline.
public final class MarkdownInlineImageGlyph: NSObject {
    private let artwork: MarkdownGlyphArtwork
    public let drawSize: CGSize
    public let baselineOffset: CGFloat
    public init(artwork: MarkdownGlyphArtwork, drawSize: CGSize, baselineOffset: CGFloat) {
        self.artwork = artwork
        self.drawSize = drawSize
        self.baselineOffset = baselineOffset
    }

    public func draw(in rect: CGRect) { artwork.draw(in: rect) }
}

/// A rendered math preview shown below the editable `$$` source while the
/// caret is inside the block (the edit-above / preview-below split). The
/// closing `$$` line reserves `drawSize.height + padding` of paragraph spacing
/// below it; the text view paints the image into that gap.
public final class MarkdownMathPreviewGlyph: NSObject {
    private let artwork: MarkdownGlyphArtwork
    public let drawSize: CGSize
    public init(artwork: MarkdownGlyphArtwork, drawSize: CGSize) {
        self.artwork = artwork
        self.drawSize = drawSize
    }

    public func draw(in rect: CGRect) { artwork.draw(in: rect) }
}

/// A visible `$$` math-fence marker drawn in the active math panel's fixed
/// source column. The literal delimiter stays in the text storage for editing
/// and saving, but its foreground is concealed so TextKit layout quirks cannot
/// make the opening and closing fences read as different columns.
public final class MarkdownMathFenceGlyph: NSObject {
    public let blockOriginID: Int
    public let role: Role
    public let font: PlatformFont
    public let color: PlatformColor

    public enum Role {
        case opening
        case closing
    }

    public init(blockOriginID: Int, role: Role, font: PlatformFont, color: PlatformColor) {
        self.blockOriginID = blockOriginID
        self.role = role
        self.font = font
        self.color = color
    }
}

public extension NSAttributedString.Key {
    static let hiMarkdownMathPreview = NSAttributedString.Key("HiMarkdownMathPreview")
    static let hiMarkdownMathFenceGlyph = NSAttributedString.Key("HiMarkdownMathFenceGlyph")
    static let hiMarkdownBulletGlyph = NSAttributedString.Key("HiMarkdownBulletGlyph")
    static let hiMarkdownCheckboxGlyph = NSAttributedString.Key("HiMarkdownCheckboxGlyph")
    static let hiMarkdownBlockImageGlyph = NSAttributedString.Key("HiMarkdownBlockImageGlyph")
    static let hiMarkdownInlineImageGlyph = NSAttributedString.Key("HiMarkdownInlineImageGlyph")
    /// Marks an inline-code span so the text view paints a rounded badge
    /// behind it (a flat `.backgroundColor` cannot round its corners or pad).
    static let hiMarkdownInlineCode = NSAttributedString.Key("HiMarkdownInlineCode")
    /// Marks a `<kbd>` or `<samp>`, which has the badge of inline code and holds Markdown.
    static let hiMarkdownKeyBadge = NSAttributedString.Key("HiMarkdownKeyBadge")
    /// The markers of text with a badge behind it.
    static let hiMarkdownBadges: [NSAttributedString.Key] = [.hiMarkdownInlineCode, .hiMarkdownKeyBadge]
    /// Marks a rendered-mode blank source line that is collapsed into paragraph
    /// spacing. Click handling uses this to keep the caret on visible content
    /// boundaries instead of inside a hidden separator newline.
    static let hiMarkdownParagraphSeparatorBlank = NSAttributedString.Key("HiMarkdownParagraphSeparatorBlank")
    /// Marks a rendered source line with no editable text, such as a generated
    /// contents list or a horizontal rule.
    static let hiMarkdownGeneratedBlockLine = NSAttributedString.Key("HiMarkdownGeneratedBlockLine")
    /// Identifies a thematic rule while live text storage shifts its range.
    static let hiMarkdownThematicBreakLine = NSAttributedString.Key("HiMarkdownThematicBreakLine")
    /// Carries whether a rendered ATX heading already has a title.
    static let hiMarkdownATXHeadingHasTitle = NSAttributedString.Key("HiMarkdownATXHeadingHasTitle")
    static let hiMarkdownOrderedListDelimiter = NSAttributedString.Key("HiMarkdownOrderedListDelimiter")
    /// Covers the source of a table currently presented as a grid, including
    /// the row separators. The editor uses this range for block navigation.
    static let hiMarkdownRenderedTable = NSAttributedString.Key("HiMarkdownRenderedTable")
    /// Identifies parsed quote rows as a table independently of the grid
    /// presentation, including when a document caret has revealed its source.
    static let hiMarkdownQuotedTableSource = NSAttributedString.Key("HiMarkdownQuotedTableSource")
    /// Covers a table temporarily showing literal source for Find and editing.
    static let hiMarkdownLiteralTable = NSAttributedString.Key("HiMarkdownLiteralTable")
    /// Marks a permanently-concealed leading block-marker run (ATX heading
    /// `# `, bullet/task marker, blockquote `> ` run). These runs never reveal
    /// — the rendered glyph is the construct's visual identity — so a caret
    /// inside them is indistinguishable from one at the content start while
    /// typing there silently rewrites the marker (`x# Heading`). The text view
    /// uses this to snap a resting caret to the run's end (the content start).
    static let hiMarkdownImageNeedsFolderAccess = NSAttributedString.Key("HiMarkdownImageNeedsFolderAccess")
    static let hiMarkdownFrozenBlockMarkup = NSAttributedString.Key("HiMarkdownFrozenBlockMarkup")
    /// An invisible quote-marker glyph retaining the empty line's body height.
    static let hiMarkdownQuoteMetricsCarrier = NSAttributedString.Key("HiMarkdownQuoteMetricsCarrier")
}
