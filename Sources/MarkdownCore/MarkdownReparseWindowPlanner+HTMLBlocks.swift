import Foundation

extension MarkdownReparseWindowPlanner {
    /// A raw HTML block runs from its opener to the next blank line. A window that ends inside
    /// one, because the edit just formed the opener or removed the blank line that ended the
    /// block, must take the rest of it: lines below the edit change from paragraphs to block
    /// content. Returns `window` unchanged when no opener sits in its trailing non-blank run.
    func closedOverHTMLBlockTail(_ window: NSRange, in source: NSString) -> NSRange {
        guard window.length > 0, window.location >= 0, NSMaxRange(window) <= source.length else { return window }

        func lineText(_ range: NSRange) -> String {
            var text = source.substring(with: range)
            while text.hasSuffix("\n") || text.hasSuffix("\r") { text.removeLast() }
            return text
        }

        // Walk the window's lines upward until a blank line: an opener in that run owns
        // every non-blank line below it.
        var end = NSMaxRange(window)
        var opensBlock = false
        while end > window.location {
            let lineRange = source.lineRange(for: NSRange(location: end - 1, length: 0))
            let text = lineText(lineRange)
            if text.allSatisfy({ $0 == " " || $0 == "\t" }) { break }
            if MarkdownParser.htmlBlockOpener(text) != nil { opensBlock = true; break }
            guard lineRange.location < end else { break }
            end = lineRange.location
        }
        guard opensBlock else { return window }

        var tail = NSMaxRange(window)
        var lines = 0
        while tail < source.length {
            let lineRange = source.lineRange(for: NSRange(location: tail, length: 0))
            if lineText(lineRange).allSatisfy({ $0 == " " || $0 == "\t" }) { break }
            tail = NSMaxRange(lineRange)
            lines += 1
            // A block this long is document-scale for the window's purposes.
            if lines > 256 { tail = source.length; break }
        }
        return NSRange(location: window.location, length: tail - window.location)
    }
}
