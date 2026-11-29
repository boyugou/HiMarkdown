import Foundation
import MarkdownCore

extension MarkdownBlockEditor {
    /// A setext heading's underline converts WITH the content line: a
    /// heading command that emitted only the ATX marker orphaned the
    /// `-----` into a thematic break (or a literal `=====` paragraph).
    /// Per CommonMark a `---`/`===` run under a NON-BLANK paragraph line is
    /// its underline (it beats the thematic-break reading), so consuming it
    /// here never eats a real thematic break.
    static func consumeSetextUnderline(
        in source: NSString,
        lineRange: NSRange,
        contentRange: NSRange,
        replacementRange: inout NSRange,
        replacement: inout String
    ) {
        let nextStart = NSMaxRange(lineRange)
        guard nextStart < source.length else { return }
        let nextLine = source.lineRange(for: NSRange(location: nextStart, length: 0))
        let content = lineContentRange(in: source, lineRange: nextLine)
        let trimmed = source.substring(with: content).trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty,
              trimmed.allSatisfy({ $0 == "-" }) || trimmed.allSatisfy({ $0 == "=" }) else {
            return
        }
        replacementRange = NSRange(
            location: contentRange.location,
            length: NSMaxRange(nextLine) - contentRange.location
        )
        let underlineText = source.substring(with: nextLine)
        replacement += String(underlineText.reversed().prefix { $0 == "\n" || $0 == "\r" }.reversed())
    }
}
