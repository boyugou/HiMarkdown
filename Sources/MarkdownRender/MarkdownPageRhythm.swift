import CoreGraphics

/// The space between two neighbors on the page. It depends only on what the two are and on
/// whether an empty line stands between them in the source.
///
/// With an empty line, that line has the height of the gap. Without one, the lower block brings
/// the gap as space above it. No block brings space below it, so gaps never add up.
struct MarkdownPageRhythm {
    enum Role: Equatable {
        /// Running text. In a list item it continues the text of the item.
        case text(inItem: Bool)
        case item
        /// What stands under a term.
        case description
        /// Small lines of source: footnotes, link targets, comments, HTML.
        case note
        case heading(level: Int)
        /// The first line of a callout.
        case title
        /// Everything with an edge of its own: a callout, code, a table, a picture, a formula.
        case panel
        /// Its edge is the end of its bar, which stands around the letters.
        case quote
        case rule
        /// A line that shows nothing, such as the closing tag of a disclosure.
        case hidden
    }

    let metrics: MarkdownPageMetrics

    func gap(from above: Role, to below: Role, acrossEmptyLine: Bool) -> CGFloat {
        switch (above, below) {
        case (_, .hidden):
            return 0
        case (.hidden, _):
            return gap(from: .text(inItem: false), to: below, acrossEmptyLine: acrossEmptyLine)
        case (.rule, .rule):
            return metrics.ruleGap
        case (.rule, _):
            return ruleGap - rise(of: below)
        case (_, .rule):
            return ruleGap + rise(of: above)
        case (.title, .panel):
            return metrics.gapFromHeadingToPanel
        case (.title, _):
            return metrics.tightGap
        case (_, .title):
            return metrics.panelGap + rise(of: above)
        case (.heading, .heading):
            return metrics.gapBetweenHeadings
        case (.heading, .panel), (.heading, .quote):
            return metrics.gapFromHeadingToPanel
        case (.heading(let level), _):
            return metrics.gapBelowHeading(level: level)
        case (_, .heading(let level)):
            return metrics.gapAboveHeading(level: level)
        case (.panel, _), (_, .panel), (.quote, _), (_, .quote):
            return metrics.panelGap + rise(of: above) - rise(of: below)
        case _ where acrossEmptyLine:
            return metrics.paragraphGap
        case (.text(let above), .text(let below)) where above == below:
            return 0
        case (.item, .text(inItem: true)), (.description, .text(inItem: true)), (.note, .text(inItem: true)):
            return 0
        case (.item, .item), (.text(inItem: true), .item), (_, .description), (_, .note), (.note, _):
            return metrics.tightGap
        default:
            return metrics.paragraphGap
        }
    }

    /// From the text to the line that is drawn through the middle of the rule's own line.
    private var ruleGap: CGFloat { metrics.ruleGap - (metrics.bodySize - metrics.ruleWidth) / 2 }

    private func rise(of role: Role) -> CGFloat {
        role == .panel ? 0 : metrics.textRise
    }
}
