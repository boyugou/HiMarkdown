import CoreGraphics

/// The distances of the written page. Each one follows from the size of the body text, so the
/// page keeps its proportions at every text size. Both editors read them from here.
///
/// The numbers are points at a body size of 17.
public struct MarkdownPageMetrics: Equatable, Sendable {
    public let bodySize: CGFloat
    let columnWidth: CGFloat

    public init(bodySize: CGFloat, columnWidth: CGFloat = 0) {
        self.bodySize = bodySize
        self.columnWidth = columnWidth
    }

    /// Scales heights.
    private var unit: CGFloat { bodySize / 17 }

    /// Scales widths. Above 24 points they grow more slowly than the text: at the accessibility
    /// sizes a list on a phone would otherwise lose half of its lines to the indent.
    private var indentUnit: CGFloat { (min(bodySize, 24) + max(0, bodySize - 24) / 3) / 17 }

    // MARK: Lists

    /// From a list marker to the text of its item.
    public var listMarkerGap: CGFloat { 7 * indentUnit }

    /// Where the text of an outermost list item starts. The marker stands to its left, whether it
    /// is a bullet, a checkbox or a number, and there is room for a number of three digits. Very
    /// large text keeps room for two.
    public var listTextIndent: CGFloat { max(44 * indentUnit, 1.55 * bodySize + listMarkerGap) }

    /// How much further in the text of each nested level starts. At the accessibility sizes the
    /// levels move closer together, so that the text of a deep one still has room on a phone.
    public var listLevelIndent: CGFloat { 28 * min(bodySize, 24) / 17 - 0.6 * max(0, bodySize - 24) }

    /// The room of a drawn bullet and of a checkbox, each with the gap behind it. Their widths put
    /// the middle of both under the middle of a number of one digit.
    public var bulletWidth: CGFloat { 1.15 * bodySize }
    public var checkboxWidth: CGFloat { 1.38 * bodySize }

    // MARK: Quotes, callouts, code

    /// From the bar of a quote or callout to its text, bar included. Each nested quote adds as much.
    public var quoteIndent: CGFloat { quoteBarWidth + 13 * indentUnit }
    public var quoteBarWidth: CGFloat { 3 }

    /// The space between the edge of a callout and its text.
    public var calloutPadding: CGFloat { 12 * unit }
    public var calloutTrailingPadding: CGFloat { 13 * indentUnit }

    /// The space between the edge of a code panel and the code.
    public var codePadding: CGFloat { 11 * unit }
    public var codeInset: CGFloat { 16 * indentUnit }
    public var lineNumberWidth: CGFloat { 38 * unit }

    /// A line of text has more empty space above its letters than below them. Next to an edge the
    /// difference shows, so this much moves from the space above the text to the space below it.
    public var textRise: CGFloat { 1.8 * unit }

    // MARK: Rhythm

    /// Between two paragraphs, and between any two pieces of running text.
    public var paragraphGap: CGFloat { 12 * unit }
    /// Between the items of a list without empty lines, and other lines that belong together.
    public var tightGap: CGFloat { 4 * unit }
    /// Around everything with an edge of its own: quotes, callouts, code, tables, pictures, formulas.
    public var panelGap: CGFloat { 16 * unit }
    /// Around a horizontal rule.
    public var ruleGap: CGFloat { 24 * unit }
    public var ruleWidth: CGFloat { 1 }

    /// Above a heading. A heading belongs to the text below it.
    public func gapAboveHeading(level: Int) -> CGFloat {
        [34, 32, 28, 22, 20, 20][min(max(level, 1), 6) - 1] * unit
    }

    /// Below a heading.
    public func gapBelowHeading(level: Int) -> CGFloat {
        (level <= 2 ? 8 : 6) * unit
    }

    /// Between a heading and the heading right below it.
    public var gapBetweenHeadings: CGFloat { 14 * unit }
    /// Between a heading and a panel right below it.
    public var gapFromHeadingToPanel: CGFloat { 12 * unit }
}
