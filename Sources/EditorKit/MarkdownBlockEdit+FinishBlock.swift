import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    /// - Parameter document: a parse of `text` to reuse. The caller passes the
    ///   editor's cached parse so a Cmd-Return inside a fence on a large document
    ///   does not trigger a fresh whole-document parse on the keystroke; defaults
    ///   to parsing `text` so the helper stays usable standalone.
    static func finishBlockEdit(
        text: String,
        selectedRange: NSRange,
        document: ParsedMarkdown? = nil
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard selectedRange.length == 0,
              isValidSelectionRange(selectedRange, in: source),
              isBeforeLineEnd(selectedRange.location, in: source) else {
            return nil
        }

        let document = document ?? MarkdownParser().parse(text)
        guard let block = document.blocks.first(where: { block in
            block.isCommandReturnFinishable && caret(selectedRange.location, isInside: block.sourceRange)
        }) else {
            return nil
        }

        let finishEdit = finishEditAfterBlockLine(block.sourceRange, in: source)
        guard finishEdit.location != selectedRange.location || !finishEdit.replacement.isEmpty else {
            return nil
        }

        return MarkdownBlockEdit(
            replacementRange: NSRange(location: finishEdit.location, length: 0),
            replacementString: finishEdit.replacement,
            selectedRangeAfterEdit: NSRange(
                location: finishEdit.location + (finishEdit.replacement as NSString).length,
                length: 0
            )
        )
    }

    private static func caret(_ location: Int, isInside range: NSRange) -> Bool {
        NSLocationInRange(location, range) || location == NSMaxRange(range)
    }

    internal static func finishEditAfterBlockLine(
        _ range: NSRange,
        in source: NSString
    ) -> (location: Int, replacement: String) {
        guard range.location != NSNotFound, range.length > 0 else {
            return (range.location, "")
        }
        let lastCharacter = max(range.location, NSMaxRange(range) - 1)
        let closingLineRange = source.lineRange(for: NSRange(location: lastCharacter, length: 0))
        let closingContentRange = lineContentRange(in: source, lineRange: closingLineRange)
        let lineEnd = NSMaxRange(closingLineRange)
        if lineEnd > NSMaxRange(closingContentRange) {
            return (lineEnd, "")
        }

        return (
            lineEnd,
            inferredNewline(in: source, lineRange: closingLineRange, insertionLocation: lineEnd)
        )
    }

    private static func isBeforeLineEnd(_ location: Int, in source: NSString) -> Bool {
        guard location < source.length else {
            return location == source.length
        }
        let character = source.character(at: location)
        return character != 10 && character != 13
    }
}

private extension MarkdownBlock {
    var isCommandReturnFinishable: Bool {
        switch kind {
        case .fencedCodeBlock, .mathBlock:
            return true
        default:
            return false
        }
    }
}
