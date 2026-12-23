import MarkdownCore
import PlatformKit

extension MarkdownAttributeRenderer {
    /// - Parameter textIndent: Where the text of an item of this level starts. A numbered task has
    ///   its number in front of that column, its checkbox at it and its text behind the checkbox.
    func applyTaskListStyle(
        in attributed: NSMutableAttributedString,
        task: MarkdownTaskListMarker,
        paragraphRange: NSRange,
        source: NSString,
        textIndent: CGFloat
    ) {
        let checkbox = metrics.checkboxWidth
        let paragraph: NSParagraphStyle
        if task.list.numberRange != nil {
            let prefix = task.list.prefixRange
            styleSubtleSourceMarkup(in: attributed, range: prefix)
            applyOrderedListMarkerStyle(in: attributed, range: prefix)
            paragraph = orderedItemParagraphStyle(
                textIndent: textIndent, marker: prefix, source: source, extraWidth: checkbox
            )
        } else {
            paragraph = indentedParagraphStyle(
                textIndent: textIndent, markerWidth: checkbox,
                prefix: hiddenPrefix(of: task.list.prefixRange, source: source)
            )
        }
        attributed.addAttribute(.paragraphStyle, value: paragraph, range: paragraphRange)

        if task.isCompleted, task.contentRange.length > 0 {
            attributed.addAttributes([
                .foregroundColor: settings.palette.color(.secondaryText),
                .strikethroughStyle: NSUnderlineStyle.single.rawValue
            ], range: task.contentRange)
        }
        applyTaskCheckbox(in: attributed, task: task)
    }

    /// Paint a checkbox over its literal source without changing any offsets.
    /// The reserved space belongs to the leading bracket, which is also the hit
    /// target for mouse and touch toggles.
    private func applyTaskCheckbox(in attributed: NSMutableAttributedString, task: MarkdownTaskListMarker) {
        let range = task.checkboxRange
        let font = bodyFont(ofSize: CGFloat(settings.bodyFontSize))
        let carrier = NSRange(location: range.location, length: 1)
        let natural = ("[" as NSString).size(withAttributes: [.font: font]).width
        attributed.addAttributes([
            .hiMarkdownCheckboxGlyph: MarkdownCheckboxGlyph(
                isChecked: task.isCompleted,
                color: task.isCompleted ? settings.palette.color(.accent) : settings.palette.color(.secondaryText)
            ),
            .foregroundColor: PlatformColor.clear,
            .font: font,
            .kern: max(0, metrics.checkboxWidth - natural)
        ], range: carrier)
        attributed.addAttributes([
            .foregroundColor: PlatformColor.clear,
            .font: MarkdownAttributeRenderer.concealedMarkupFont,
            .kern: 0
        ], range: NSRange(location: range.location + 1, length: range.length - 1))
    }
}
