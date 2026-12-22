import Foundation
import MarkdownCore

extension MarkdownHTMLExporter.Renderer {
    /// `html` with `dir="rtl"` on its element when the blocks it was made from start with a
    /// right-to-left letter. What is inside a list, quote, or table takes the direction of the whole.
    func addingDirection(to html: String, from blocks: ArraySlice<MarkdownBlock>) -> String {
        guard nestingDepth == 0, let first = blocks.first, let last = blocks.last else { return html }
        switch first.kind {
        case .unorderedListItem, .orderedListItem, .taskListItem, // Each list of the run has its own.
             .htmlBlock, .frontMatter, .fencedCodeBlock, .indentedCodeBlock, .mathBlock, .thematicBreak,
             .tableOfContents: return html
        default: break
        }
        let start = first.sourceRange.location
        return addingDirection(
            to: html, text: nsSource,
            range: NSRange(location: start, length: NSMaxRange(last.sourceRange) - start)
        )
    }

    func addingDirection(to html: String, text: String) -> String {
        guard nestingDepth == 0 else { return html }
        let source = text as NSString
        return addingDirection(to: html, text: source, range: NSRange(location: 0, length: source.length))
    }

    private func addingDirection(to html: String, text: NSString, range: NSRange) -> String {
        guard html.hasPrefix("<"),
              MarkdownWritingDirection.ofFirstLetter(in: text, range: range) == .rightToLeft else { return html }
        let name = html.dropFirst().prefix { $0.isLetter || $0.isNumber }
        return "<\(name) dir=\"rtl\"\(html[name.endIndex...])"
    }
}
