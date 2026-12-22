import MarkdownCore
import PlatformKit

/// A formula inside a table cell. The editor draws formulas in running text
/// itself; cells are laid out as text with attachments.
public final class MarkdownInlineMathAttachment: NSTextAttachment {
    public let latex: String
    public let pointSize: CGFloat
    private let cachedImage: PlatformImage?
    private let attachmentRect: CGRect

    public init(latex: String, definitions: [String] = [], pointSize: CGFloat, color: PlatformColor) {
        self.latex = latex
        self.pointSize = pointSize
        let formula = MathFormula(
            latex: latex,
            display: false,
            definitions: definitions,
            pointSize: pointSize,
            color: color
        )
        cachedImage = formula?.image
        // The offset of the image's bottom edge from the text baseline, which
        // is negative below it.
        attachmentRect = formula.map {
            CGRect(origin: CGPoint(x: 0, y: -$0.baselineDepth), size: $0.size)
        } ?? .zero
        super.init(data: nil, ofType: nil)
        if let cachedImage {
            self.image = cachedImage
            self.bounds = attachmentRect
            // TextKit 1 (`NSLayoutManager`, used by the offscreen table-grid
            // raster) sizes and draws an attachment through its cell, which AppKit
            // normally synthesizes from the real `.image`. Because the `image`
            // setter here is a deliberate no-op (the getter serves `cachedImage`),
            // that synthesis never happens and the glyph lays out at ~1pt, so a
            // `$…$` table cell came out blank. An explicit image cell restores
            // correct sizing and drawing. (The live editor is TextKit 2, which
            // drops attachments entirely and paints math via a glyph overlay, so
            // this cell only matters on the raster path.)
            // The image cell otherwise rests on the text baseline, ignoring the
            // `bounds` depth TextKit 2 honors, so a tall inline expression in a
            // table cell floated above the baseline. Carry the same depth through
            // an overridden baseline offset (`bounds.origin.y`, i.e. `-depth`) so
            // the cell's content drops to sit that far below the baseline and both
            // layout engines seat the math identically.
            // An image exists only when this runs on the main thread, which
            // `init(imageCell:)` requires.
            #if canImport(AppKit)
            let cell = MainActor.assumeIsolated { BaselineOffsetImageCell(imageCell: cachedImage) }
            cell.baselineOffset = CGPoint(x: 0, y: attachmentRect.origin.y)
            attachmentCell = cell
            #endif
        }
    }

    required init?(coder: NSCoder) {
        latex = ""
        pointSize = PlatformFont.systemFontSize
        cachedImage = nil
        attachmentRect = .zero
        super.init(coder: coder)
    }

    // `NSTextAttachment`'s own unarchiving routes through `init(data:ofType:)`,
    // so a subclass that declares designated initializers must override it (with
    // safe defaults, like `init?(coder:)`) or archiving a text storage that
    // contains this attachment traps on an unimplemented initializer.
    public override init(data contentData: Data?, ofType uti: String?) {
        latex = ""
        pointSize = PlatformFont.systemFontSize
        cachedImage = nil
        attachmentRect = .zero
        super.init(data: contentData, ofType: uti)
    }

    public override var image: PlatformImage? {
        get { cachedImage }
        set {}
    }

    public override func attachmentBounds(
        for textContainer: NSTextContainer?,
        proposedLineFragment lineFrag: CGRect,
        glyphPosition position: CGPoint,
        characterIndex charIndex: Int
    ) -> CGRect {
        attachmentRect
    }
}

#if canImport(AppKit)
/// An image attachment cell whose baseline offset is configurable. The default
/// `NSTextAttachmentCell` rests an image on the text baseline; math needs to sit
/// its content `depth` below the baseline (matching the TextKit 2 `bounds`
/// path), which `cellBaselineOffset()` is the only TextKit 1 hook for.
///
/// macOS-only: it backs the offscreen TextKit-1 table-grid raster. The live iOS
/// editor (and the macOS TextKit-2 editor) paint inline math via the glyph
/// overlay, not an attachment cell.
private final class BaselineOffsetImageCell: NSTextAttachmentCell {
    // `cellBaselineOffset()` is a nonisolated protocol requirement, so it cannot
    // read main-actor state. The offset is set once when the attachment is built
    // and only read during main-thread TextKit 1 layout, so it is safe to treat
    // as nonisolated.
    nonisolated(unsafe) var baselineOffset: CGPoint = .zero
    override func cellBaselineOffset() -> CGPoint { baselineOffset }
}
#endif
