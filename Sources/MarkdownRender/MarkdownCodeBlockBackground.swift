import MarkdownCore
import PlatformKit

/// Carries the colors for a fenced/indented code block's background panel.
///
/// Applied as the `.hiMarkdownCodeBlock` attribute over every code-block range
/// (fence delimiters and content) so `MarkdownTextView` can draw one rounded,
/// full-width panel behind the block — a unified code surface — instead of
/// the ragged per-glyph `.backgroundColor` rectangles AppKit paints by default.
///
/// `blockOriginID` is the panel drawer's merge key: two attribute runs are part
/// of the same panel iff they carry the same `blockOriginID`. It is a stable
/// value (the parser-derived block source location), not class identity, so a
/// partial re-render that rewrites the attribute over only part of a block (e.g.
/// when the caret enters it) still merges with the unchanged remainder into one
/// panel rather than splitting into vertical segments.
public final class MarkdownCodeBlockBackground {
    public let fill: PlatformColor
    public let border: PlatformColor
    public let labelColor: PlatformColor
    public let blockOriginID: Int
    /// The fenced block's language identifier (e.g. "swift"), shown as a small
    /// label in the panel's bottom-right chrome. `nil` for indented code or a bare
    /// fence with no language.
    public let language: String?
    /// From the left and the right edge of the text column to the panel. A panel in a list item, a
    /// quote or a callout starts at the text around it.
    public let leadingInset: CGFloat
    public let trailingInset: CGFloat
    /// The room between the panel's edges and its first and last line. The paragraph styles of
    /// these lines keep it free.
    public let topPadding: CGFloat
    public let bottomPadding: CGFloat

    /// The same panel in text that starts at the right. The code in it still starts at the left.
    var mirrored: MarkdownCodeBlockBackground {
        MarkdownCodeBlockBackground(
            fill: fill, border: border, labelColor: labelColor, blockOriginID: blockOriginID, language: language,
            leadingInset: trailingInset, trailingInset: leadingInset, topPadding: topPadding,
            bottomPadding: bottomPadding
        )
    }

    /// Each line of indented code is a block. They share this `blockOriginID`.
    static let indentedCodeID = -1

    public init(
        fill: PlatformColor,
        border: PlatformColor,
        labelColor: PlatformColor,
        blockOriginID: Int,
        language: String? = nil,
        leadingInset: CGFloat = 0,
        trailingInset: CGFloat = 0,
        topPadding: CGFloat = 0,
        bottomPadding: CGFloat = 0
    ) {
        self.fill = fill
        self.border = border
        self.labelColor = labelColor
        self.blockOriginID = blockOriginID
        self.language = language
        self.leadingInset = leadingInset
        self.trailingInset = trailingInset
        self.topPadding = topPadding
        self.bottomPadding = bottomPadding
    }
}

/// Presentation-only line number styling for code block body lines.
///
/// The attribute is attached to code content ranges, never inserted into the
/// string, so source text, save, copy, and undo remain Markdown-only.
public final class MarkdownCodeLineNumberStyle: Hashable {
    public let color: PlatformColor
    public let gutterWidth: CGFloat
    public let lineNumber: Int

    public init(color: PlatformColor, gutterWidth: CGFloat, lineNumber: Int) {
        self.color = color
        self.gutterWidth = gutterWidth
        self.lineNumber = lineNumber
    }

    public static func == (lhs: MarkdownCodeLineNumberStyle, rhs: MarkdownCodeLineNumberStyle) -> Bool {
        lhs.lineNumber == rhs.lineNumber && lhs.gutterWidth == rhs.gutterWidth && lhs.color == rhs.color
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(lineNumber)
        hasher.combine(gutterWidth)
        hasher.combine(color)
    }
}

/// Identifies an entire non-editable line of a code panel, including its
/// indentation and line ending. The two edges point at opposite ends of the code.
public enum MarkdownCodeFenceEdge: Hashable, Sendable {
    case opening, closing
}

public extension NSAttributedString.Key {
    static let hiMarkdownCodeBlock = NSAttributedString.Key("HiMarkdownCodeBlock")
    static let hiMarkdownCodeFenceEdge = NSAttributedString.Key("HiMarkdownCodeFenceEdge")
    static let hiMarkdownCodeLineNumbers = NSAttributedString.Key("HiMarkdownCodeLineNumbers")
    /// The parsed opening offset carried by a fence in Source Code Mode.
    static let hiMarkdownSourceFenceOrigin = NSAttributedString.Key("HiMarkdownSourceFenceOrigin")
    /// Per-line gutter number for the whole document in Source Code Mode (reuses
    /// `MarkdownCodeLineNumberStyle`); kept distinct from the code-block key so
    /// the two gutters draw with their own positioning.
    static let hiMarkdownSourceLineNumbers = NSAttributedString.Key("HiMarkdownSourceLineNumbers")
}
