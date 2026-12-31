import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Installs the per-line gutter number style over a code block's content.
    ///
    /// `language` exempts diagram carriers: a `mermaid` block's content is
    /// concealed under a rendered image, so a gutter would draw stray digits
    /// beside the diagram. Pass the fenced block's language (nil for indented
    /// code, which always numbers).
    func applyCodeLineNumberAttributes(
        to attributed: NSMutableAttributedString,
        range: NSRange,
        source: NSString,
        startingAt firstLineNumber: Int = 1,
        language: String? = nil
    ) {
        let gutter = codeLineNumberGutterWidth
        guard settings.showsCodeBlockLineNumbers, gutter > 0,
              language?.lowercased() != "mermaid",
              range.length > 0,
              range.location >= 0,
              NSMaxRange(range) <= attributed.length else {
            return
        }

        var lineNumber = firstLineNumber
        var location = range.location
        while location < NSMaxRange(range) {
            var lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            lineRange = NSIntersectionRange(lineRange, range)
            guard lineRange.length > 0 else { break }
            attributed.addAttribute(
                .hiMarkdownCodeLineNumbers,
                value: MarkdownCodeLineNumberStyle(
                    color: codeLineNumberColor(),
                    gutterWidth: gutter,
                    lineNumber: lineNumber
                ),
                range: lineRange
            )
            location = NSMaxRange(lineRange)
            lineNumber += 1
        }
    }
}
