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

        let marker = "[!\(kind.rawValue.uppercased())]"
        // Chosen before typing, the callout starts empty with the caret in its body.
        if selectedRange.length == 0, MarkdownStyledLine(in: source, at: selectedRange.location).isEmptyParagraph {
            return insertionEdit(in: source, selectedRange: selectedRange) { newline in
                let start = "> \(marker)\(newline)> "
                return (start, start.utf16.count)
            }
        }

        // A caret inside an alert toggles the WHOLE block: computing from
        // the caret's line alone inserted a second marker line above a body
        // line, or stripped only the marker and left the bodies quoted.
        let affectedRange = alertBlockExpandedRange(
            in: source,
            around: affectedLineRange(in: source, selectedRange: selectedRange)
        )
        let lines = splitLinesPreservingEndings(source.substring(with: affectedRange))
        guard let firstLine = lines.first else { return nil }

        let replacements: [MarkdownBlockEdit.SourceReplacement]
        switch alertMarkerKind(in: firstLine) {
        case kind?:
            replacements = removingAlertPrefixes(from: lines, startingAt: affectedRange.location)
        case .some:
            guard let open = firstLine.range(of: "[!"),
                  let close = firstLine.range(of: "]", range: open.lowerBound..<firstLine.endIndex) else {
                return nil
            }
            let token = NSRange(open.lowerBound..<close.upperBound, in: firstLine)
            let range = NSRange(location: affectedRange.location + token.location, length: token.length)
            replacements = [.init(range: range, text: marker)]
        case nil:
            let newline = trailingLineEnding(of: firstLine) ?? "\n"
            replacements = insertingAlertPrefixes(
                into: lines, startingAt: affectedRange.location, header: "> \(marker)\(newline)"
            )
        }

        return MarkdownBlockEdit.replacing(replacements, in: source, preserving: selectedRange)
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
        guard afterMarker[afterMarker.index(after: closing)...].trimmingCharacters(in: .whitespaces).isEmpty
        else { return nil }
        return MarkdownBlock.AlertKind(rawValue: typeText)
    }

    private static func removingAlertPrefixes(
        from lines: [String], startingAt location: Int
    ) -> [MarkdownBlockEdit.SourceReplacement] {
        var offset = location
        var replacements: [MarkdownBlockEdit.SourceReplacement] = []
        for (index, line) in lines.enumerated() {
            let length = index == 0
                ? line.utf16.count
                : MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: line)
            if let length {
                replacements.append(.init(range: NSRange(location: offset, length: length), text: ""))
            }
            offset += line.utf16.count
        }
        return replacements
    }

    private static func insertingAlertPrefixes(
        into lines: [String], startingAt location: Int, header: String
    ) -> [MarkdownBlockEdit.SourceReplacement] {
        var offset = location
        var replacements: [MarkdownBlockEdit.SourceReplacement] = []
        for (index, line) in lines.enumerated() {
            var prefix = index == 0 ? header : ""
            if MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: line) == nil { prefix += "> " }
            if !prefix.isEmpty {
                replacements.append(.init(range: NSRange(location: offset, length: 0), text: prefix))
            }
            offset += line.utf16.count
        }
        return replacements
    }

    private static func trailingLineEnding(of line: String) -> String? {
        if line.hasSuffix("\r\n") { return "\r\n" }
        if line.hasSuffix("\n") { return "\n" }
        if line.hasSuffix("\r") { return "\r" }
        return nil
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
