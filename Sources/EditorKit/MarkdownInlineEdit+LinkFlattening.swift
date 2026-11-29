import Foundation
import MarkdownCore

extension MarkdownInlineEditor {
    /// Replaces complete inline links (`[text](dest)`) in `text` with their
    /// link text. Escaped brackets and bare brackets pass through unchanged.
    static func flatteningInlineLinks(in text: String) -> String {
        guard text.contains("](") else { return text }
        guard let regex = MarkdownRegexCache.regex(#"\[([^\[\]]*)\]\([^()]*\)"#) else { return text }
        let ns = text as NSString
        var result = text
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            guard let whole = Range(match.range, in: result),
                  let inner = Range(match.range(at: 1), in: result) else { continue }
            result.replaceSubrange(whole, with: String(result[inner]))
        }
        return result
    }
}
