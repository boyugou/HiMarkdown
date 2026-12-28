import Foundation
import MarkdownCore

public enum MarkdownPairedDelimiterTyping {
    private static let delimiters = [
        "*": "*",
        "_": "_",
        "`": "`",
        "\"": "\"",
        "'": "'",
        "[": "]",
        "(": ")"
    ]

    /// Check the typed key before fetching the document or converting its selection.
    private static let typedDelimiters = Set(delimiters.keys).union(delimiters.values)
    private static let emphasisDelimiters: Set<String> = ["*", "_"]

    public static func handles(_ key: String) -> Bool {
        key.utf8.count == 1 && typedDelimiters.contains(key)
    }

    /// The empty pair synthesized by the immediately preceding typing edit.
    /// Editors discard it on a source edit or when the selection leaves its gap.
    public struct EmphasisPair {
        fileprivate let start: Int
        fileprivate let openers: String

        private var count: Int { openers.utf8.count }
        private var closingRange: NSRange { NSRange(location: caret.location, length: count) }
        public var caret: NSRange { NSRange(location: start + count, length: 0) }

        fileprivate func matches(_ source: NSString, selection: NSRange) -> Bool {
            let range = NSRange(location: start, length: 2 * count)
            return selection == caret && NSMaxRange(range) <= source.length
                && source.substring(with: range) == openers + String(openers.reversed())
        }

        public func whitespaceEdit(in text: String, selection: NSRange, whitespace: String) -> MarkdownInlineEdit? {
            guard whitespace == " " || whitespace == "\t",
                  matches(text as NSString, selection: selection) else { return nil }
            return MarkdownInlineEdit(
                replacementRange: closingRange,
                replacementString: whitespace,
                selectedRangeAfterEdit: NSRange(location: caret.location + 1, length: 0)
            )
        }

        public func backspacePlan(in text: String, selection: NSRange) -> Plan? {
            guard matches(text as NSString, selection: selection) else { return nil }
            let remaining = openers.dropLast()
            let pair = remaining.isEmpty ? nil : EmphasisPair(start: start, openers: String(remaining))
            let edit = MarkdownInlineEdit(
                replacementRange: NSRange(location: caret.location - 1, length: 2),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: caret.location - 1, length: 0)
            )
            return Plan(edit: edit, emphasisPair: pair)
        }

        /// A split moves the typing position past the draft. Replace only the
        /// synthetic suffix with the existing Return command's replacement.
        public func returnEdit(
            in text: String,
            selection: NSRange,
            applying edit: MarkdownBlockEdit
        ) -> MarkdownBlockEdit {
            guard edit.replacementRange == caret, matches(text as NSString, selection: selection) else { return edit }
            return MarkdownBlockEdit(
                replacementRange: closingRange,
                replacementString: edit.replacementString,
                selectedRangeAfterEdit: edit.selectedRangeAfterEdit
            )
        }

        public func lineBreakEdit(in text: String, selection: NSRange) -> MarkdownBlockEdit? {
            let source = text as NSString
            guard matches(source, selection: selection) else { return nil }
            let line = source.lineRange(for: caret)
            let newline = MarkdownLineEndingInference.inferredNewline(
                in: source, lineRange: line, insertionLocation: caret.location
            )
            return MarkdownBlockEdit(
                replacementRange: closingRange,
                replacementString: newline,
                selectedRangeAfterEdit: NSRange(location: caret.location + newline.utf16.count, length: 0)
            )
        }
    }

    public struct Plan {
        public let edit: MarkdownInlineEdit
        public let emphasisPair: EmphasisPair?
    }

    public static func plan(
        text: String,
        selectedRange: NSRange,
        delimiter: String,
        emphasisPair: EmphasisPair?
    ) -> Plan? {
        if let pair = emphasisPair, emphasisDelimiters.contains(delimiter),
           pair.matches(text as NSString, selection: selectedRange) {
            let widerPair = EmphasisPair(start: pair.start, openers: pair.openers + delimiter)
            return Plan(
                edit: MarkdownInlineEdit(
                    replacementRange: selectedRange,
                    replacementString: delimiter + delimiter,
                    selectedRangeAfterEdit: widerPair.caret
                ),
                emphasisPair: widerPair
            )
        }

        guard let edit = edit(text: text, selectedRange: selectedRange, delimiter: delimiter) else { return nil }
        let openedEmphasis = selectedRange.length == 0 && emphasisDelimiters.contains(delimiter)
            && edit.replacementString == delimiter + delimiter
        let pair = openedEmphasis ? EmphasisPair(start: selectedRange.location, openers: delimiter) : nil
        return Plan(edit: edit, emphasisPair: pair)
    }

    /// Wraps `selectedText` in an emphasis delimiter, hoisting leading/trailing
    /// spaces and tabs outside the pair so the delimiters stay flanking. Returns
    /// nil when there is no edge whitespace (the plain wrap is already correct) or
    /// when the selection is entirely whitespace (nothing to emphasize), so the
    /// caller falls back to its default wrap.
    private static func emphasisWrapHoistingEdgeWhitespace(
        _ selectedText: String, delimiter: String, closingDelimiter: String,
        selectedRange: NSRange, delimiterLength: Int
    ) -> MarkdownInlineEdit? {
        let lead = selectedText.prefix { $0 == " " || $0 == "\t" }
        let trail = String(selectedText.reversed().prefix { $0 == " " || $0 == "\t" }.reversed())
        guard lead.count + trail.count > 0 else { return nil }
        let coreStart = selectedText.index(selectedText.startIndex, offsetBy: lead.count)
        let coreEnd = selectedText.index(selectedText.endIndex, offsetBy: -trail.count)
        guard coreStart < coreEnd else { return nil }
        let core = String(selectedText[coreStart..<coreEnd])
        let leadLength = (String(lead) as NSString).length
        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: String(lead) + delimiter + core + closingDelimiter + trail,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + leadLength + delimiterLength,
                length: (core as NSString).length
            )
        )
    }

    public static func edit(text: String, selectedRange: NSRange, delimiter: String) -> MarkdownInlineEdit? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source) else {
            return nil
        }

        guard let range = Range(selectedRange, in: text) else {
            return nil
        }

        let delimiterLength = (delimiter as NSString).length
        let selectedText = String(text[range])
        guard !selectedText.contains(where: { $0.isNewline }) else {
            return nil
        }

        if let closingDelimiter = closingDelimiterToSkip(for: delimiter) {
            guard selectedRange.length == 0,
                  selectedRange.location + delimiterLength <= source.length,
                  source
                      .substring(with: NSRange(location: selectedRange.location, length: delimiterLength)) ==
                      closingDelimiter else {
                return nil
            }

            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location + delimiterLength,
                    length: 0
                )
            )
        }

        guard !isMarkdownFenceTypingContext(delimiter: delimiter, source: source, selectedRange: selectedRange) else {
            return nil
        }

        guard !isInsideFencedCodeBlock(delimiter: delimiter, source: source, selectedRange: selectedRange) else {
            return nil
        }

        guard let closingDelimiter = delimiters[delimiter] else {
            return nil
        }

        if selectedRange.length > 0 {
            var wrapRange = selectedRange
            if emphasisDelimiters.contains(delimiter) {
                let line = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
                let start = max(
                    selectedRange.location,
                    MarkdownBlockMarkerParser.inlineContentStart(in: source, line: line)
                )
                guard start < NSMaxRange(selectedRange) else { return nil }
                wrapRange = NSRange(location: start, length: NSMaxRange(selectedRange) - start)
            }
            let wrappedText = source.substring(with: wrapRange)
            // Emphasis delimiters (`*`/`_`) are flanking: leading/trailing
            // whitespace inside the wrap makes them non-flanking so they render
            // literally (`*word *`). Hoist that whitespace outside the pair. Code,
            // quote, and bracket pairs keep an interior space as valid content.
            if delimiter == "*" || delimiter == "_",
               let hoisted = emphasisWrapHoistingEdgeWhitespace(
                   wrappedText, delimiter: delimiter, closingDelimiter: closingDelimiter,
                   selectedRange: wrapRange, delimiterLength: delimiterLength
               ) {
                return hoisted
            }
            return MarkdownInlineEdit(
                replacementRange: wrapRange,
                replacementString: delimiter + wrappedText + closingDelimiter,
                selectedRangeAfterEdit: NSRange(
                    location: wrapRange.location + delimiterLength,
                    length: wrapRange.length
                )
            )
        }

        if emphasisDelimiters.contains(delimiter),
           MarkdownInlineEscaping.isEscaped(location: selectedRange.location, in: text)
           || isLeadingEmphasisTyping(delimiter, in: source, at: selectedRange.location) {
            return nil
        }

        // Skip past an identical next character only for SYMMETRIC delimiters
        // (closing == opening, e.g. `*`, `` ` ``, `"`): typing the second copy of
        // something already present should glide over it. An asymmetric opener
        // (`[`, `(`) has no such "type the closing copy" semantics — typing it
        // before an existing `[`/`(` must insert a new pair, not silently drop
        // the keystroke and advance the caret.
        if closingDelimiter == delimiter,
           selectedRange.location + delimiterLength <= source.length,
           source.substring(with: NSRange(location: selectedRange.location, length: delimiterLength)) == delimiter {
            return MarkdownInlineEdit(
                replacementRange: selectedRange,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(
                    location: selectedRange.location + delimiterLength,
                    length: 0
                )
            )
        }

        if delimiter == "_" || delimiter == "'" {
            // Word boundaries govern opening a pair. An existing closing marker
            // can still be typed over immediately after its contents.
            let caret = range.lowerBound
            let before = caret == text.startIndex ? nil : text[text.index(before: caret)]
            let after = caret == text.endIndex ? nil : text[caret]
            if isWordCharacter(before) || isWordCharacter(after) { return nil }
        }
        if delimiter == "`", hasUnclosedLeadingCodeRun(in: text[..<range.lowerBound]) {
            return nil
        }

        return MarkdownInlineEdit(
            replacementRange: selectedRange,
            replacementString: delimiter + closingDelimiter,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + delimiterLength,
                length: 0
            )
        )
    }

    /// An opening run at the start of a block is ambiguous with list and rule
    /// syntax. Let the user type it and its closing run literally. Once that
    /// span has closed and typing has moved beyond it, inline pairing resumes.
    private static func isLeadingEmphasisTyping(_ marker: String, in source: NSString, at location: Int) -> Bool {
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        let typedPrefix = NSRange(location: line.location, length: location - line.location)
        let start = MarkdownBlockMarkerParser.inlineContentStart(in: source, line: typedPrefix)
        let prefix = source.substring(with: NSRange(location: start, length: location - start))
        let firstMarker = marker.first
        let inner = prefix.drop { $0 == " " || $0 == "\t" }
        guard !inner.isEmpty else { return true }
        guard inner.first == firstMarker else { return false }
        let leadingRun = inner.prefix { $0 == firstMarker }
        guard inner[leadingRun.endIndex...].contains(where: { $0 == firstMarker }) else { return true }
        let length = inner.utf16.count
        return !MarkdownParser().parseInlineSpans(String(inner)).contains { span in
            guard span.sourceRange.location == 0, NSMaxRange(span.sourceRange) < length else { return false }
            switch span.kind {
            case .emphasis, .strong, .strongEmphasis: return true
            default: return false
            }
        }
    }

    /// At line start we insert backticks literally so the user can type a fence.
    /// If the line becomes inline code, its closing run must also be typed
    /// literally. A shorter run inside double-backtick code is content.
    private static func hasUnclosedLeadingCodeRun(in prefix: Substring) -> Bool {
        let lineStart = prefix.lastIndex(where: \.isNewline).map { prefix.index(after: $0) } ?? prefix.startIndex
        let source = String(prefix[lineStart...]) as NSString
        let start = blockStart(in: source, line: NSRange(location: 0, length: source.length))
        let line = Substring(source.substring(from: start)).drop { $0 == " " || $0 == "\t" }
        let opener = line.prefix { $0 == "`" }
        guard !opener.isEmpty, opener.count <= 2 else { return false }

        var rest = line[opener.endIndex...]
        while let start = rest.firstIndex(of: "`") {
            let run = rest[start...].prefix { $0 == "`" }
            if run.count == opener.count { return false }
            rest = rest[run.endIndex...]
        }
        return true
    }

    private static func isMarkdownFenceTypingContext(
        delimiter: String,
        source: NSString,
        selectedRange: NSRange
    ) -> Bool {
        guard delimiter == "`",
              selectedRange.length == 0,
              selectedRange.location <= source.length else {
            return false
        }

        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let content = lineContentRange(in: source, lineRange: lineRange)
        let start = blockStart(in: source, line: content)
        let line = source.substring(with: NSRange(location: start, length: NSMaxRange(content) - start))
        return line.allSatisfy { character in
            character == " " || character == "\t" || character == "`"
        }
    }

    /// Where a code fence can start in a line: at its beginning, or behind the marker of a list item.
    private static func blockStart(in source: NSString, line: NSRange) -> Int {
        MarkdownListMarkerGeometry(in: source, line: line)?.contentLocation ?? line.location
    }

    private static func isInsideFencedCodeBlock(
        delimiter: String,
        source: NSString,
        selectedRange: NSRange
    ) -> Bool {
        guard delimiter == "`",
              selectedRange.length == 0,
              selectedRange.location <= source.length else {
            return false
        }

        let currentLineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        guard let fence = MarkdownFenceScanner.openFence(in: source, before: currentLineRange.location) else {
            return false
        }
        let line = lineContentRange(in: source, lineRange: currentLineRange)
        let isBlank = MarkdownListMarkerGeometry.leadingIndent(in: source, line: line).length == line.length
        return isBlank || !fence.isOutsideItem(line, in: source)
    }

    private static func lineContentRange(in source: NSString, lineRange: NSRange) -> NSRange {
        var length = lineRange.length
        while length > 0 {
            let character = source.character(at: lineRange.location + length - 1)
            if character == 10 || character == 13 {
                length -= 1
            } else {
                break
            }
        }

        return NSRange(location: lineRange.location, length: length)
    }

    private static func closingDelimiterToSkip(for delimiter: String) -> String? {
        delimiters.first { $0.value == delimiter && $0.key != delimiter }?.value
    }

    private static func isWordCharacter(_ character: Character?) -> Bool {
        guard let character else { return false }
        return character == "_" || character.isLetter || character.isNumber
    }
}
