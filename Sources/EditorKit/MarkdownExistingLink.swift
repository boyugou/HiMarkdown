import Foundation
import MarkdownCore

/// An occurrence of a link in the document. Reference links carry their
/// resolved value, but changing one occurrence never rewrites its definition.
public struct MarkdownExistingLink {
    public let span: MarkdownSpan
    public let destination: String
    public let isReference: Bool
    public let canRemove: Bool

    private let title: String?
    private let inlineDestinationRange: NSRange?

    public init?(span: MarkdownSpan, source: NSString) {
        guard case let .link(destination, title) = span.kind, span.sourceRange.length > 0,
              MarkdownSelectionRangeValidator.isValid(span.sourceRange, in: source),
              MarkdownSelectionRangeValidator.isValid(span.contentRange, in: source) else { return nil }
        let inlineDestinationRange = span.linkDestinationRange
        guard inlineDestinationRange.map({ MarkdownSelectionRangeValidator.isValid($0, in: source) }) ?? true
        else { return nil }
        let explicitLabel = span.openingMarkupRange.length == 1
            && source.character(at: span.sourceRange.location) == 0x5B
        self.span = span
        self.destination = destination
        self.title = title
        self.isReference = explicitLabel && inlineDestinationRange == nil
        self.canRemove = explicitLabel
        self.inlineDestinationRange = inlineDestinationRange
    }

    /// The link a command at `selection` refers to. A written `[label](address)`
    /// wins over an automatic link that overlaps it.
    public static func enclosing(
        _ selection: NSRange, in source: NSString, spans: [MarkdownSpan], includesMarkup: Bool = false
    ) -> MarkdownExistingLink? {
        var automatic: MarkdownExistingLink?
        for span in spans {
            let label = span.contentRange
            let withinLabel = selection.location >= label.location && NSMaxRange(selection) <= NSMaxRange(label)
            let withinMarkup = includesMarkup && NSLocationInRange(selection.location, span.sourceRange)
                && NSMaxRange(selection) <= NSMaxRange(span.sourceRange)
            guard withinLabel || withinMarkup || selection == span.sourceRange,
                  let link = MarkdownExistingLink(span: span, source: source) else { continue }
            if link.canRemove { return link }
            automatic = link
        }
        return automatic
    }

    /// Newlines and control characters cannot appear in an inline destination.
    /// Relative paths, heading fragments and external URLs are all supported.
    public static func allowsDestination(_ destination: String) -> Bool {
        !destination.isEmpty && destination.rangeOfCharacter(from: .newlines.union(.controlCharacters)) == nil
    }

    public func updatingDestination(
        to destination: String, source: NSString, selection: NSRange
    ) -> MarkdownInlineEdit? {
        guard Self.allowsDestination(destination), !destination.isLiterallyEqual(to: self.destination),
              containsLabel(selection) else { return nil }
        let escaped = destination.replacingOccurrences(of: "\\", with: "\\\\")
        let literal = MarkdownInlineEditor.markdownDestinationLiteral(escaped)
        if let range = inlineDestinationRange {
            let keepsAngles = source.substring(with: range).hasPrefix("<")
            return MarkdownInlineEdit(
                replacementRange: range,
                replacementString: keepsAngles && !literal.hasPrefix("<") ? "<\(literal)>" : literal,
                selectedRangeAfterEdit: selection
            )
        }

        let sourceLabel = source.substring(with: span.contentRange)
        let label = canRemove ? sourceLabel : Self.literalLabel(sourceLabel)
        let suffix = title.map { " \"\(Self.escapedTitle($0))\"" } ?? ""
        let replacement = "[\(label)](\(literal)\(suffix))"
        if canRemove {
            return replacingOccurrence(with: replacement, labelOffset: 1, selection: selection)
        }
        let original = sourceLabel as NSString
        let start = Self.literalLabel(original.substring(to: selection.location - span.contentRange.location)).utf16
            .count
        let end = Self.literalLabel(original.substring(to: NSMaxRange(selection) - span.contentRange.location)).utf16
            .count
        return MarkdownInlineEdit(
            replacementRange: span.sourceRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: span.sourceRange.location + 1 + start, length: end - start)
        )
    }

    public func removingMarkup(source: NSString, selection: NSRange) -> MarkdownInlineEdit? {
        guard canRemove, containsLabel(selection) else { return nil }
        return replacingOccurrence(
            with: source.substring(with: span.contentRange),
            labelOffset: 0,
            selection: selection
        )
    }

    public func containsLabel(_ selection: NSRange) -> Bool {
        let label = span.contentRange
        return selection.location >= label.location
            && MarkdownSelectionRangeValidator.isValid(selection, sourceLength: NSMaxRange(label))
    }

    private func replacingOccurrence(
        with replacement: String, labelOffset: Int, selection: NSRange
    ) -> MarkdownInlineEdit {
        let offset = selection.location - span.contentRange.location
        return MarkdownInlineEdit(
            replacementRange: span.sourceRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: span.sourceRange.location + labelOffset + offset,
                length: selection.length
            )
        )
    }

    private static func literalLabel(_ text: String) -> String {
        var result = ""
        for character in text {
            if #"\[]*_`<>~!^$=|"#.contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }

    private static func escapedTitle(_ title: String) -> String {
        var result = ""
        for character in title {
            // The outer link scanner balances parentheses before reading quotes.
            if "\\\"()".contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }
}
