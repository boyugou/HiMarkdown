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
        var counters: [Int: Int] = [:]   // depth -> next ordinal
        var lastItemDepth = 0
        var i = index
        loop: while i < ordered.count {
            let block = ordered[i]
            switch block.kind {
            case .unorderedListItem, .orderedListItem, .taskListItem:
                let depth = MarkdownRTFExporter.listDepth(forMarkup: block.markupRange, in: source)
                // Clamp the left indent: a very deeply nested list could push the
                // twip value past signed-16-bit (32767) and wrap negative in
                // strict RTF readers.
                let indent = min(360 * (depth + 1), 30000)
                let content = source === nsSource
                    ? renderInline(in: block.contentRange)
                    : renderInlineMarkdown(substring(source, block.contentRange))
                let marker = listMarker(block: block, depth: depth, counters: &counters)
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
    private func listMarker(block: MarkdownBlock, depth: Int, counters: inout [Int: Int]) -> String {
        switch block.kind {
        case .taskListItem(let isCompleted):
            // U+2611 ballot box with check, U+2610 empty ballot box.
            let scalar: Unicode.Scalar = isCompleted ? "\u{2611}" : "\u{2610}"
            return MarkdownRTFExporter.escapeText(String(scalar))
        case .orderedListItem:
            // A new run starts at the item's literal number, so `5. five`
            // renders as 5. — matching the HTML and DOCX exporters.
            let ordinal = counters[depth] ?? literalOrderedStart(of: block) ?? 1
            counters[depth] = ordinal + 1
            return MarkdownRTFExporter.escapeText("\(ordinal).")
        default:
            counters[depth] = 1
            return "\\bullet"
        }
    }

    /// The literal number of an ordered item's marker (`5.` → 5).
    private func literalOrderedStart(of block: MarkdownBlock) -> Int? {
        guard let markupRange = block.markupRange else { return nil }
        let markup = substring(nsSource, markupRange)
        let digits = markup.drop { $0 == " " || $0 == "\t" }.prefix { $0.isNumber }
        return Int(digits)
    }
}

extension MarkdownRTFExporter {
    /// Indent depth of a list item from the leading whitespace of its markup
    /// (two spaces per level), matching the editor's `listDepth`.
    static func listDepth(forMarkup markupRange: NSRange?, in source: NSString) -> Int {
        MarkdownListIndent.depth(of: markupRange, in: source)
    }

}
