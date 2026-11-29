import Foundation
import MarkdownCore

public struct MarkdownFootnoteEdit {
    public let replacements: [(range: NSRange, replacement: String)]
    public let selectedRangeAfterEdit: NSRange

    public static func edit(text: String, selectedRange: NSRange) -> MarkdownFootnoteEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source),
              let selectedTextRange = Range(selectedRange, in: text) else {
            return nil
        }

        let label = nextNumericLabel(in: source)
        let reference = "[^\(label)]"
        let selectedText = String(text[selectedTextRange])
        let definitionPrefix = definitionSeparator(for: source, insertionLocation: selectedRange.location)
        let definition = "\(definitionPrefix)[^\(label)]: "
        let inlineReplacement = selectedText + reference

        if selectedRange.location == source.length, selectedRange.length == 0 {
            let replacement = reference + definition
            return MarkdownFootnoteEdit(
                replacements: [(selectedRange, replacement)],
                selectedRangeAfterEdit: NSRange(location: source.length + (replacement as NSString).length, length: 0)
            )
        }

        return MarkdownFootnoteEdit(
            replacements: [
                (selectedRange, inlineReplacement),
                (NSRange(location: source.length, length: 0), definition),
            ],
            selectedRangeAfterEdit: NSRange(
                location: source.length + (reference as NSString).length + (definition as NSString).length,
                length: 0
            )
        )
    }

    private static func nextNumericLabel(in source: NSString) -> Int {
        let pattern = #"\[\^([0-9]+)\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return 1
        }

        let range = NSRange(location: 0, length: source.length)
        let highest = regex.matches(in: source as String, range: range)
            .compactMap { match -> Int? in
                guard match.numberOfRanges > 1 else {
                    return nil
                }
                return Int(source.substring(with: match.range(at: 1)))
            }
            .max() ?? 0

        return highest + 1
    }

    private static func definitionSeparator(for source: NSString, insertionLocation: Int) -> String {
        let newline = MarkdownLineEndingInference.lineEndingBeforeInsertion(
            in: source,
            insertionLocation: max(0, min(insertionLocation, source.length))
        ) ?? MarkdownLineEndingInference.lineEnding(in: source, startingAt: 0, before: source.length) ?? "\n"

        guard source.length > 0 else {
            return newline + newline
        }

        let text = source as String
        if text.hasSuffix(newline + newline) {
            return ""
        }

        if text.hasSuffix(newline) {
            return newline
        }

        return newline + newline
    }
}
