import Foundation
import MarkdownCore

extension MarkdownClipboardProjection {
    func quotedRun(containing index: Int) -> Range<Int> {
        var start = index
        var end = index + 1
        while start > 0, blocks[start - 1].kind == .quote { start -= 1 }
        while end < blocks.count, blocks[end].kind == .quote { end += 1 }
        return start..<end
    }

    /// Remove one quote prefix per line and map both selection boundaries onto
    /// that inner document. Its unselected lines can open a code fence or table.
    func quotedText(in run: Range<Int>, selection: NSRange, nesting: Int) -> String {
        let origin = blocks[run.lowerBound].sourceRange.location
        var start = selection.location - origin
        var end = NSMaxRange(selection) - origin
        var inner = ""
        for index in run {
            let block = blocks[index]
            let prefix = NSRange(
                location: block.sourceRange.location,
                length: block.contentRange.location - block.sourceRange.location
            )
            start -= min(prefix.length, max(0, selection.location - prefix.location))
            end -= min(prefix.length, max(0, NSMaxRange(selection) - prefix.location))
            let lineEnd = index + 1 < run.upperBound
                ? blocks[index + 1].sourceRange.location
                : NSMaxRange(block.sourceRange)
            inner += source.substring(with: NSRange(location: NSMaxRange(prefix), length: lineEnd - NSMaxRange(prefix)))
        }
        let selected = NSRange(location: start, length: end - start)
        guard selected.length > 0 else { return "" }
        guard nesting < 32 else { return (inner as NSString).substring(with: selected) }
        let nested = MarkdownClipboardProjection(document: parser.parse(inner), options: parser.syntaxOptions)
        return nested.text(in: selected, nesting: nesting + 1)
    }
}
