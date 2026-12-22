import Foundation
import MarkdownCore
import NaturalLanguage

/// The language an exported file declares. Readers use it to choose fonts,
/// hyphenation and a voice, so a wrong value is worse than none.
public enum MarkdownDocumentLanguage {
    /// A `lang` or `language` value in the front matter wins. Otherwise the
    /// prose decides, and nil means it is too short or too mixed to tell.
    public static func tag(for parsed: ParsedMarkdown) -> String? {
        let source = parsed.source as NSString
        for key in ["lang", "language"] {
            if let value = MarkdownFrontMatter.scalar(forKey: key, in: source)?.value, isWellFormed(value) {
                return value
            }
        }
        let sample = prose(in: parsed)
        guard sample.contains(where: \.isLetter) else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value >= 0.6,
              best.key != .undetermined else { return nil }
        return best.key.rawValue
    }

    private static func isWellFormed(_ tag: String) -> Bool {
        tag.range(of: "^[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8})*$", options: .regularExpression) != nil
    }

    /// Code, formulas and addresses are not words in any language.
    private static func prose(in parsed: ParsedMarkdown) -> String {
        let source = parsed.source as NSString
        var sample = ""
        for block in parsed.blocks.sorted(by: { $0.sourceRange.location < $1.sourceRange.location }) {
            switch block.kind {
            case .heading, .paragraph, .quote, .unorderedListItem, .orderedListItem, .taskListItem, .alert,
                 .tableHeaderRow, .tableDataRow, .definitionTerm, .definitionDescription, .footnoteDefinition:
                guard NSMaxRange(block.contentRange) <= source.length else { continue }
                for line in source.substring(with: block.contentRange).split(whereSeparator: \.isNewline) {
                    sample += MarkdownInlineText.visible(in: String(line)) + "\n"
                }
            default:
                continue
            }
            if sample.utf16.count > 4000 { break }
        }
        return sample
    }
}
