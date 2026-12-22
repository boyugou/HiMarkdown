import Foundation
import MarkdownCore

public enum MarkdownInlineStyle {
    case code
    case emphasis
    case strong
    case strikethrough
    case inlineMath
    case highlight

    /// Display name for the undo menu (`"Undo Bold"` etc.).
    public var actionName: String {
        switch self {
        case .code: return "Code"
        case .emphasis: return "Italic"
        case .strong: return "Bold"
        case .strikethrough: return "Strikethrough"
        case .inlineMath: return "Inline Math"
        case .highlight: return "Highlight"
        }
    }

    /// The styles that a span of this kind shows, the outermost first. Empty for links, tags and
    /// other spans that are more than a style.
    static func styles(of kind: MarkdownSpan.Kind) -> [Self] {
        switch kind {
        case .strong: [.strong]
        case .emphasis: [.emphasis]
        case .strongEmphasis: [.strong, .emphasis]
        case .code: [.code]
        case .strikethrough: [.strikethrough]
        case .inlineMath: [.inlineMath]
        case .highlight: [.highlight]
        default: []
        }
    }

    public var delimiter: String {
        switch self {
        case .code:
            return "`"
        case .emphasis:
            return "*"
        case .strong:
            return "**"
        case .strikethrough:
            return "~~"
        case .inlineMath:
            return "$"
        case .highlight:
            return "=="
        }
    }

    public var removalDelimiters: [String] {
        switch self {
        case .code, .strikethrough, .inlineMath, .highlight:
            return [delimiter]
        case .emphasis:
            return ["*", "_"]
        case .strong:
            return ["**", "__"]
        }
    }
}

public struct MarkdownInlineEdit: Equatable {
    public let replacementRange: NSRange
    public let replacementString: String
    public let selectedRangeAfterEdit: NSRange

    public init(replacementRange: NSRange, replacementString: String, selectedRangeAfterEdit: NSRange) {
        self.replacementRange = replacementRange
        self.replacementString = replacementString
        self.selectedRangeAfterEdit = selectedRangeAfterEdit
    }
}

public enum MarkdownInlineEditor {
    public static func pairedDelimiterTypingEdit(
        text: String,
        selectedRange: NSRange,
        delimiter: String
    ) -> MarkdownInlineEdit? {
        MarkdownPairedDelimiterTyping.edit(
            text: text,
            selectedRange: selectedRange,
            delimiter: delimiter
        )
    }

    public static func edit(text: String, selectedRange: NSRange, style: MarkdownInlineStyle) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        guard let range = Range(selectedRange, in: text) else {
            return nil
        }

        let delimiter = style.delimiter
        let delimiterLength = delimiter.utf16.count
        let selectedText = String(text[range])

        for removalDelimiter in style.removalDelimiters {
            if let unwrappedEdit = editByRemovingDelimiters(
                text: text,
                selectedRange: selectedRange,
                selectedText: selectedText,
                delimiter: removalDelimiter,
                delimiterLength: removalDelimiter.utf16.count
            ) {
                return unwrappedEdit
            }
        }

        // Keep the delimiters hugging the content: if the selection has leading
        // or trailing whitespace (including a newline, e.g. a line-spanning
        // selection that captures the trailing `\n`), wrap only the inner text so
        // the result is valid emphasis (`** word **` or `**word\n**` would
        // otherwise render literally because a delimiter adjacent to whitespace
        // doesn't open/close).
        let isEdgeWhitespace: (Character) -> Bool = { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" }
        let leadingWhitespace = selectedText.prefix(while: isEdgeWhitespace)
        let trailingWhitespace = String(selectedText.reversed().prefix(while: isEdgeWhitespace).reversed())
        let coreStart = selectedText.index(selectedText.startIndex, offsetBy: leadingWhitespace.count)
        let coreEnd = selectedText.index(selectedText.endIndex, offsetBy: -trailingWhitespace.count)
        let core = coreStart < coreEnd ? String(selectedText[coreStart..<coreEnd]) : ""

        if core.isEmpty {
            // An empty delimiter pair with the caret between it, ready to type.
            // A whitespace-only selection has no content to emphasize (a delimiter
            // adjacent to whitespace renders literally), so place the empty pair
            // before the whitespace and keep the whitespace rather than wrapping
            // it into invalid `**   **`.
            let replacement = delimiter + delimiter + selectedText
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: replacement,
                selectedRangeAfterEdit: NSRange(location: selectedRange.location + delimiterLength, length: 0)
            )
        }

        let replacement = String(leadingWhitespace) + delimiter + core + delimiter + trailingWhitespace
        let leadingLength = (String(leadingWhitespace) as NSString).length
        let coreLength = (core as NSString).length
        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + leadingLength + delimiterLength,
                length: coreLength
            )
        )
    }

    public static func emptyPairDeletionEdit(
        text: String,
        selectedRange: NSRange,
        protectedSpans: (() -> [MarkdownSpan])? = nil
    ) -> MarkdownInlineEdit? {
        MarkdownEmptyPairDeletion.backwardEdit(text: text, selectedRange: selectedRange, protectedSpans: protectedSpans)
    }

    public static func emptyPairForwardDeletionEdit(
        text: String,
        selectedRange: NSRange,
        protectedSpans: (() -> [MarkdownSpan])? = nil
    ) -> MarkdownInlineEdit? {
        MarkdownEmptyPairDeletion.forwardEdit(text: text, selectedRange: selectedRange, protectedSpans: protectedSpans)
    }

    public static func editByRemovingDelimiters(
        text: String,
        selectedRange: NSRange,
        selectedText: String,
        delimiter: String,
        delimiterLength: Int
    ) -> MarkdownInlineEdit? {
        if selectedRange.length > 0 {
            // The selection itself spans the delimiters (`**word**` selected):
            // strip them so the toggle un-formats rather than double-wrapping.
            if let inside = editByRemovingDelimitersInsideSelection(
                text: text,
                selectedRange: selectedRange,
                selectedText: selectedText,
                delimiter: delimiter,
                delimiterLength: delimiterLength
            ) {
                return inside
            }
            return editByRemovingDelimitersAroundSelection(
                text: text,
                selectedRange: selectedRange,
                selectedText: selectedText,
                delimiter: delimiter,
                delimiterLength: delimiterLength
            )
        }

        return editByRemovingDelimitersAroundInsertionPoint(
            text: text,
            selectedRange: selectedRange,
            delimiter: delimiter,
            delimiterLength: delimiterLength
        )
    }
}
