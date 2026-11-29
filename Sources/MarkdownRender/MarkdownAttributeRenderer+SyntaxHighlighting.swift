import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {

    /// Applies token colors for a fenced code block to absolute document
    /// ranges. Unknown languages and invalid ranges are no-ops so rendering
    /// stays robust while the user edits incomplete fences.
    func applySyntaxHighlighting(
        to attributed: NSMutableAttributedString,
        contentRange: NSRange,
        language: String?,
        source: String
    ) {
        guard contentRange.length > 0 else { return }
        let nsSource = source as NSString
        guard contentRange.location >= 0,
              contentRange.location + contentRange.length <= nsSource.length else {
            return
        }

        let content = nsSource.substring(with: contentRange)
        guard let tokens = SyntaxHighlightDispatcher.tokens(in: content, language: language) else {
            return
        }

        let theme = SyntaxTheme(codeBlockTheme: settings.codeBlockTheme, palette: settings.palette)
        let documentLength = attributed.length
        for token in tokens {
            let location = contentRange.location + token.range.location
            let length = token.range.length
            guard length > 0,
                  location >= contentRange.location,
                  location + length <= contentRange.location + contentRange.length,
                  location + length <= documentLength else {
                continue
            }

            attributed.addAttribute(
                .foregroundColor,
                value: theme.color(for: token.kind),
                range: NSRange(location: location, length: length)
            )
        }
    }
}
