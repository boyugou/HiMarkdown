import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    /// Toggles an alert callout of `kind` over the lines the
    /// selection touches. An alert is a blockquote whose first line is a
    /// `> [!KIND]` marker (KIND ∈ note/tip/important/warning/caution).
    ///
    /// - Lines already an alert of the same `kind` are unwrapped: the marker
    ///   line is dropped and the `>` prefix is stripped from the body, leaving
    ///   plain paragraphs (toggle off).
    /// - Lines that are an alert of a different kind have only their marker
    ///   line's kind switched.
    /// - Otherwise the lines are wrapped: each gains a `>` prefix (lines already
    ///   quoted keep their single prefix) and a `> [!KIND]` marker line is
    ///   inserted above them.
    static func alertEdit(kind: MarkdownBlock.AlertKind, text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard isValidSelectionRange(selectedRange, in: source) else { return nil }

        // A caret inside an alert toggles the WHOLE block: computing from
        // the caret's line alone inserted a second marker line above a body
        // line, or stripped only the marker and left the bodies quoted.
        let affectedRange = alertBlockExpandedRange(
            in: source,
            around: affectedLineRange(in: source, selectedRange: selectedRange)
        )
        var lines = splitLinesPreservingEndings(source.substring(with: affectedRange))
        guard !lines.isEmpty else { return nil }

        let marker = "[!\(kind.rawValue.uppercased())]"
        let newline = trailingLineEnding(of: lines[0]) ?? "\n"

        let replacement: String
        if let existing = alertMarkerKind(in: lines[0]) {
            if existing == kind {
                replacement = lines.dropFirst().map(strippingBlockquotePrefix).joined()
            } else {
                lines[0] = replacingAlertMarker(in: lines[0], with: marker)
                replacement = lines.joined()
            }
        } else {
            let quoted = lines.map(ensuringBlockquotePrefix).joined()
            replacement = "> \(marker)\(newline)" + quoted
        }

        return MarkdownBlockEdit(
            replacementRange: affectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: affectedRange.location, length: (replacement as NSString).length)
        )
    }

    /// The alert kind of a `> [!KIND]` marker line, or nil when the line is not
    /// a bare alert marker. Mirrors the parser's marker recognition.
    private static func alertMarkerKind(in line: String) -> MarkdownBlock.AlertKind? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix(">") else { return nil }
        let afterMarker = trimmed.dropFirst().drop(while: { $0 == " " || $0 == "\t" })
        guard afterMarker.hasPrefix("[!"), let closing = afterMarker.firstIndex(of: "]") else { return nil }
        let typeStart = afterMarker.index(afterMarker.startIndex, offsetBy: 2)
        guard typeStart <= closing else { return nil }
        let typeText = afterMarker[typeStart..<closing].trimmingCharacters(in: .whitespaces).lowercased()
        guard afterMarker[afterMarker.index(after: closing)...].trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return MarkdownBlock.AlertKind(rawValue: typeText)
    }

    private static func replacingAlertMarker(in line: String, with marker: String) -> String {
        guard let open = line.range(of: "[!"),
              let close = line.range(of: "]", range: open.lowerBound..<line.endIndex) else {
            return line
        }
        return line.replacingCharacters(in: open.lowerBound..<close.upperBound, with: marker)
    }

    private static func strippingBlockquotePrefix(_ line: String) -> String {
        guard let length = MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: line) else { return line }
        return String(line.dropFirst(length))
    }

    private static func ensuringBlockquotePrefix(_ line: String) -> String {
        guard MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: line) == nil else { return line }
        let (content, ending) = splitTrailingLineEnding(line)
        return "> " + content + ending
    }

    private static func trailingLineEnding(of line: String) -> String? {
        if line.hasSuffix("\r\n") { return "\r\n" }
        if line.hasSuffix("\n") { return "\n" }
        if line.hasSuffix("\r") { return "\r" }
        return nil
    }

    private static func splitTrailingLineEnding(_ line: String) -> (content: String, ending: String) {
        if let ending = trailingLineEnding(of: line) {
            return (String(line.dropLast(ending.count)), ending)
        }
        return (line, "")
    }

    /// Expands `range` to the contiguous run of quote-prefixed lines around
    /// it WHEN that run opens with an alert marker; otherwise returns
    /// `range` unchanged (plain wrap behavior).
    private static func alertBlockExpandedRange(in source: NSString, around range: NSRange) -> NSRange {
        var start = range.location
        while start > 0 {
            let previous = source.lineRange(for: NSRange(location: start - 1, length: 0))
            guard MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(
                in: source.substring(with: previous)
            ) != nil else { break }
            start = previous.location
        }
        var end = NSMaxRange(range)
        while end < source.length {
            let next = source.lineRange(for: NSRange(location: end, length: 0))
            guard MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(
                in: source.substring(with: next)
            ) != nil else { break }
            end = NSMaxRange(next)
        }
        let expanded = NSRange(location: start, length: end - start)
        guard expanded != range,
              let firstLine = splitLinesPreservingEndings(source.substring(with: expanded)).first,
              alertMarkerKind(in: firstLine) != nil else {
            return range
        }
        return expanded
    }

}
