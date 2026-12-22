import Foundation

extension MarkdownParser {
    /// Recovers inline constructs that cross a soft break inside a paragraph or
    /// quote. The regular scanners already emit all matches confined to one line.
    func multiLineInlineSpans(_ source: String, blocks: [MarkdownBlock]) -> [MarkdownSpan] {
        var markers: SoftBreakMarkers = [.link, .code, .htmlTag]
        if syntaxOptions.inlineMath { markers.insert(.math) }
        return softBreakSpans(in: source, blocks: blocks, markers: markers) { text, possible in
            var spans: [MarkdownSpan] = []
            if possible.contains(.link) {
                spans = parseLinks(text)
                spans.append(contentsOf: parseImages(text))
            }
            if possible.contains(.math) { spans.append(contentsOf: parseInlineMath(text)) }
            if possible.contains(.code) { spans.append(contentsOf: parseCodeSpans(text)) }
            if possible.contains(.htmlTag) {
                spans.append(contentsOf: parseHTMLUnderlineSpans(text))
                spans.append(contentsOf: parseHTMLRubySpans(text))
                spans.append(contentsOf: parseHTMLInlineTagSpans(text))
            }
            return spans
        }
    }
}
