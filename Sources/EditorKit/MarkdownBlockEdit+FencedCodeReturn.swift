import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    static func fencedCodeExitEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        currentLine: String
    ) -> MarkdownBlockEdit? {
        if let scaffold = fencedCodeScaffoldEdit(
            source: source,
            selectedRange: selectedRange,
            lineRange: lineRange,
            currentLine: currentLine
        ) {
            return scaffold
        }

        guard currentLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              selectedRange.location <= NSMaxRange(lineRange) else {
            return nil
        }

        let nextLineLocation = NSMaxRange(lineRange)
        guard let closingLineRange = nextNonBlankLineRange(in: source, startingAt: nextLineLocation) else {
            return unclosedFenceExitEdit(
                source: source,
                selectedRange: selectedRange,
                lineRange: lineRange
            )
        }

        let closingContentRange = lineContentRange(in: source, lineRange: closingLineRange)
        let closingLine = source.substring(with: closingContentRange)
        guard let closingMarker = MarkdownFenceMarkerParser.marker(in: closingLine),
              isInsideMatchingFence(source: source, before: lineRange.location, closingMarker: closingMarker) else {
            return nil
        }

        let closingLineEnd = NSMaxRange(closingContentRange)
        let nextInsertionLocation = NSMaxRange(closingLineRange)
        if nextInsertionLocation > closingLineEnd {
            return MarkdownBlockEdit(
                replacementRange: NSRange(location: nextInsertionLocation, length: 0),
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: nextInsertionLocation, length: 0)
            )
        }

        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: closingLineEnd, length: 0),
            replacementString: newline,
            selectedRangeAfterEdit: NSRange(location: closingLineEnd + (newline as NSString).length, length: 0)
        )
    }

    static func fencedCodeContentReturnEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        currentLine: String
    ) -> MarkdownBlockEdit? {
        let indentation = leadingWhitespace(in: currentLine)
        guard !indentation.isEmpty else {
            return nil
        }

        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        let replacement = newline + indentation
        return MarkdownBlockEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(
                location: selectedRange.location + (replacement as NSString).length,
                length: 0
            )
        )
    }

    private static func fencedCodeScaffoldEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange,
        currentLine: String
    ) -> MarkdownBlockEdit? {
        guard selectedRange.length == 0 else {
            return nil
        }

        let contentRange = lineContentRange(in: source, lineRange: lineRange)
        guard selectedRange.location == NSMaxRange(contentRange),
              let marker = MarkdownFenceMarkerParser.marker(in: currentLine),
              !closesUnmatchedFence(marker, in: source, before: lineRange.location),
              !fenceIsClosed(marker, in: source, startingAt: NSMaxRange(lineRange)) else {
            return nil
        }

        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        let replacement = newline + newline + marker.text
        return MarkdownBlockEdit(
            replacementRange: selectedRange,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: selectedRange.location + (newline as NSString).length, length: 0)
        )
    }

    /// True when a later line closes `marker`. The fence the caret sits on
    /// already has its closing fence, so Return must not scaffold a second
    /// closer — that would split the block, drop its body out, and leave the
    /// original closer re-opening an unclosed fence over the rest of the
    /// document.
    private static func fenceIsClosed(
        _ marker: MarkdownFenceMarker,
        in source: NSString,
        startingAt start: Int
    ) -> Bool {
        var location = start
        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let line = source.substring(with: lineContentRange(in: source, lineRange: lineRange))
            if let fence = MarkdownFenceMarkerParser.marker(in: line), fence.closes(marker) {
                return true
            }
            let next = NSMaxRange(lineRange)
            if next <= location { break }
            location = next
        }
        return false
    }

    private static func nextNonBlankLineRange(in source: NSString, startingAt start: Int) -> NSRange? {
        var location = start
        while location < source.length {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let contentRange = lineContentRange(in: source, lineRange: lineRange)
            let line = source.substring(with: contentRange)
            if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return lineRange
            }

            let next = NSMaxRange(lineRange)
            if next <= location { break }
            location = next
        }

        return nil
    }

    private static func leadingWhitespace(in line: String) -> String {
        let prefix = line.prefix { character in
            character == " " || character == "\t"
        }
        return String(prefix)
    }

    private static func unclosedFenceExitEdit(
        source: NSString,
        selectedRange: NSRange,
        lineRange: NSRange
    ) -> MarkdownBlockEdit? {
        guard let openMarker = unclosedFenceMarker(source: source, before: lineRange.location) else {
            return nil
        }

        let newline = inferredNewline(in: source, lineRange: lineRange, insertionLocation: selectedRange.location)
        let insertionLocation = NSMaxRange(lineRange)
        let replacement = openMarker + newline
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: insertionLocation, length: 0),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: insertionLocation + (replacement as NSString).length, length: 0)
        )
    }

    private static func unclosedFenceMarker(source: NSString, before limit: Int) -> String? {
        unmatchedFenceMarker(source: source, before: limit)?.text
    }

    private static func isInsideMatchingFence(
        source: NSString,
        before limit: Int,
        closingMarker: MarkdownFenceMarker
    ) -> Bool {
        closingMarker.closes(unmatchedFenceMarker(source: source, before: limit))
    }

    private static func closesUnmatchedFence(
        _ marker: MarkdownFenceMarker,
        in source: NSString,
        before limit: Int
    ) -> Bool {
        marker.closes(unmatchedFenceMarker(source: source, before: limit))
    }

    /// True when `limit` sits inside an open (not-yet-closed) fenced code block.
    /// Return must not auto-continue a list/blockquote marker that appears as
    /// literal code there — the content is verbatim, not Markdown structure.
    static func isInsideOpenFence(source: NSString, before limit: Int) -> Bool {
        unmatchedFenceMarker(source: source, before: limit) != nil
    }

    private static func unmatchedFenceMarker(source: NSString, before limit: Int) -> MarkdownFenceMarker? {
        var location = 0
        var openMarker: MarkdownFenceMarker?
        while location < limit {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            // Allocation-free peek: only lines whose first non-blank char can
            // begin a fence are substring-ed and parsed.
            if MarkdownFenceMarkerParser.lineStartsWithCandidate(
                in: source, lineRange: lineRange,
                candidates: { (char: unichar) -> Bool in char == 0x60 || char == 0x7E }
            ) {
                let line = source.substring(with: lineContentRange(in: source, lineRange: lineRange))
                if let fence = MarkdownFenceMarkerParser.marker(in: line) {
                    if openMarker == nil {
                        openMarker = fence
                    } else if fence.closes(openMarker) {
                        openMarker = nil
                    }
                }
            }

            let next = NSMaxRange(lineRange)
            if next <= location { break }
            location = next
        }

        return openMarker
    }
}
