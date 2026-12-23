import Foundation

extension MarkdownRTFExporter.Renderer {
    /// Renders a list run starting at `ordered[index]` into a sequence of
    /// indented marker paragraphs, returning the RTF plus the index past the
    /// run. Each item is one paragraph: a left indent proportional to its nest
    /// depth, a hanging first-line indent, the marker (`\bullet`, `n.`, or a
    /// task checkbox), then the item's inline content.
    ///
    /// Ordered-list numbering is tracked per depth, so a sublist restarts and a
    /// return to a shallower depth continues from where that level left off.
    /// Non-item continuation blocks within the run (paragraph continuations,
    /// nested code) attach to the current item as further indented paragraphs.
    func renderListRun(_ source: NSString, _ ordered: [MarkdownBlock], from index: Int) -> (rtf: String, runEnd: Int) {
        var output = String()
        var listDepths = MarkdownListIndent.DepthResolver(source: source)
        var counters: [Int: (delimiter: unichar, next: Int)] = [:]
        var lastItemDepth = 0
        var i = index
        loop: while i < ordered.count {
            let block = ordered[i]
            switch block.kind {
            case .unorderedListItem, .orderedListItem, .taskListItem:
                let depth = listDepths.depth(of: block.markupRange)
                // Clamp the left indent: a very deeply nested list could push the
                // twip value past signed-16-bit (32767) and wrap negative in
                // strict RTF readers.
                let indent = min(360 * (depth + 1), 30000)
                let heading = block.headingOfListItem(in: source)
                let text = heading?.contentRange ?? block.contentRange
                var content = source === nsSource
                    ? renderInline(in: text)
                    : renderInlineMarkdown(substring(source, text))
                if case .heading(let level)? = heading?.kind { content = headingText(content, level: level) }
                let marker = listMarker(block: block, source: source, depth: depth, counters: &counters)
                // Deeper levels reset when we step back out, so clear counters
                // strictly deeper than the current item.
                for key in counters.keys where key > depth { counters[key] = nil }
                lastItemDepth = depth
                output += "\\pard\\li\(indent)\\fi-360\\sa40 " + marker + "\\tab " + content + "\\par\n"
                i += 1
            case .blank:
                i += 1
            case .paragraph, .indentedCodeBlock:
                // A continuation line under the current item: indent past the
                // marker and emit as a plain paragraph.
                let indent = min(360 * (lastItemDepth + 2), 30000)
                let trimmed = String(substring(source, block.contentRange).drop { $0 == " " || $0 == "\t" })
                output += "\\pard\\li\(indent)\\sa40 " + renderInlineMarkdown(trimmed) + "\\par\n"
                i += 1
            default:
                break loop
            }
        }
        return (output, i)
    }

    /// The marker run for a list item: `\bullet` for unordered, `n.` for
    /// ordered (advancing the per-depth counter), and an empty/checked box
    /// symbol for task items.
    private func listMarker(
        block: MarkdownBlock, source: NSString, depth: Int, counters: inout [Int: (delimiter: unichar, next: Int)]
    ) -> String {
        let checkbox: String
        if case .taskListItem(let isCompleted, _) = block.kind {
            checkbox = MarkdownRTFExporter.escapeText(isCompleted ? "\u{2611}" : "\u{2610}")
        } else {
            checkbox = ""
        }
        switch block.kind {
        case .taskListItem(_, isOrdered: false):
            counters[depth] = nil
            return checkbox
        case .orderedListItem, .taskListItem(_, isOrdered: true):
            let marker = MarkdownListMarkerGeometry(in: source, line: block.sourceRange)
            let delimiter = marker?.delimiter ?? 0x2E
            let start = marker?.numberRange.flatMap { Int(source.substring(with: $0)) } ?? 1
            let counter = counters[depth]
            let ordinal = counter?.delimiter == delimiter ? counter?.next ?? start : start
            counters[depth] = (delimiter, ordinal + 1)
            let symbol = delimiter == 0x29 ? ")" : "."
            return MarkdownRTFExporter.escapeText("\(ordinal)\(symbol)") + (checkbox.isEmpty ? "" : " " + checkbox)
        default:
            counters[depth] = nil
            return "\\bullet"
        }
    }
}
