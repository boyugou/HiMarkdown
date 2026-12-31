import Foundation
import MarkdownCore

/// A draft uses native line endings where the cell's Markdown uses HTML breaks.
/// Parse the same syntax as the grid, then map attributes back to the draft.
struct MarkdownTableDraftSyntax {
    let spans: [MarkdownSpan]

    init(source: String, parser: MarkdownParser) {
        guard source.rangeOfCharacter(from: .newlines) != nil else {
            spans = parser.parseAllInlineSpans(source)
            return
        }
        var display = ""
        var offsets = [0]
        var draftOffset = 0
        var trailingSlashes = 0
        for character in source {
            let width = character.utf16.count
            if character.isNewline {
                // Use the same escaping as a saved cell beside a hard break.
                let marker = String(repeating: "\\", count: trailingSlashes) + "<br>"
                display += marker
                offsets.append(contentsOf: repeatElement(draftOffset, count: marker.utf16.count - 1))
                offsets.append(draftOffset + width)
            } else {
                display.append(character)
                offsets.append(contentsOf: (draftOffset + 1)...(draftOffset + width))
            }
            draftOffset += width
            trailingSlashes = character == "\\" ? trailingSlashes + 1 : 0
        }

        func map(_ range: NSRange) -> NSRange {
            guard range.location != NSNotFound else { return range }
            let start = offsets[range.location]
            return NSRange(location: start, length: offsets[NSMaxRange(range)] - start)
        }
        spans = parser.parseAllInlineSpans(display).map { span in
            MarkdownSpan(
                kind: span.kind,
                sourceRange: map(span.sourceRange),
                openingMarkupRange: map(span.openingMarkupRange),
                contentRange: map(span.contentRange),
                closingMarkupRange: map(span.closingMarkupRange),
                linkDestinationRange: span.linkDestinationRange.map(map)
            )
        }
    }

    func revealedSpans(at selection: NSRange) -> Set<Int> {
        var result: Set<Int> = []
        for (index, span) in spans.enumerated() {
            // Clicks at either end of visible content keep that layout. A
            // selection of a delimiter or a caret within it exposes the syntax.
            if selection.length == 0, selection.location >= span.contentRange.location,
               selection.location <= NSMaxRange(span.contentRange) { continue }
            for marker in [span.concealedOpeningRange, span.closingMarkupRange] where marker.length > 0 {
                let touches = selection.length == 0
                    ? NSLocationInRange(selection.location, marker)
                    : NSIntersectionRange(selection, marker).length > 0
                if touches { result.insert(index) }
            }
        }
        return result
    }
}
