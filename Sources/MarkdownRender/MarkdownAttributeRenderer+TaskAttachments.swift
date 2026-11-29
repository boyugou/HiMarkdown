import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// Paints a real checkbox glyph (checked or unchecked box) over the concealed `[x]` / `[ ]`
    /// marker. The literal marker stays in storage (source fidelity), colored
    /// clear, keeping its body font so the 3-character box reserves enough
    /// width for the glyph. The text view paints the checkbox over that box
    /// (see MarkdownTextView.drawCheckboxGlyphs). NSTextAttachment cannot be
    /// used — TextKit 2 strips attachments off non-U+FFFC characters.
    func applyTaskCheckboxAttachment(
        in attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        isChecked: Bool
    ) {
        guard let checkboxRange = taskCheckboxRange(in: block, source: source),
              checkboxRange.length > 0,
              NSMaxRange(checkboxRange) <= attributed.length else {
            return
        }
        // Reserve a box (checkbox glyph + a clear gap) on the leading `[` via
        // `.kern`, and collapse the remaining `x]` / ` ]` to zero width, so the
        // task text begins a consistent distance after the checkbox instead of
        // butting against it. The leading `- ` is already collapsed by the
        // frozen-markup pass.
        let font = bodyFont(ofSize: CGFloat(settings.bodyFontSize))
        let carrier = NSRange(location: checkboxRange.location, length: 1)
        let carrierChar = (attributed.string as NSString).substring(with: carrier)
        let natural = (carrierChar as NSString).size(withAttributes: [.font: font]).width
        let boxWidth = CGFloat(settings.bodyFontSize) * 1.5
        attributed.addAttributes(
            [
                .hiMarkdownCheckboxGlyph: MarkdownCheckboxGlyph(
                    isChecked: isChecked,
                    color: isChecked ? settings.palette.color(.accent) : settings.palette.color(.secondaryText)
                ),
                .foregroundColor: PlatformColor.clear,
                .font: font,
                .kern: max(0, boxWidth - natural)
            ],
            range: carrier
        )
        if checkboxRange.length > 1 {
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: 1),
                .kern: 0
            ], range: NSRange(location: checkboxRange.location + 1, length: checkboxRange.length - 1))
        }
    }

    func taskCheckboxRange(in block: MarkdownBlock, source: String) -> NSRange? {
        let nsSource = source as NSString
        guard block.sourceRange.location != NSNotFound,
              block.sourceRange.location + block.sourceRange.length <= nsSource.length else {
            return nil
        }

        let line = nsSource.substring(with: block.sourceRange)
        let pattern = #"^[ \t]*[-+*][ \t](\[[ xX]\])(?=[ \t]|$)"#
        guard let regex = MarkdownRegexCache.regex(pattern),
              let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else {
            return nil
        }

        return NSRange(
            location: block.sourceRange.location + match.range(at: 1).location,
            length: match.range(at: 1).length
        )
    }
}
