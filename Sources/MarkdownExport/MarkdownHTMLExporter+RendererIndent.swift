import Foundation
import MarkdownCore

extension MarkdownHTMLExporter.Renderer {
    /// Strips the shortest run of space/tab characters common to every non-blank
    /// line. Used to remove the list-content indent from a fenced code body
    /// absorbed into a list item — `   code` becomes `code`.
    public func stripCommonLeadingIndent(_ text: String) -> String {
        MarkdownExport.stripCommonLeadingIndent(text)
    }

    /// Drops leading space/tab characters from a range, used to strip a
    /// continuation paragraph's list indent before inline rendering.
    func trimmingLeadingWhitespace(_ range: NSRange) -> NSRange {
        let skipped = MarkdownHTMLExporter.leadingWhitespace(of: range, in: nsSource)
        return NSRange(location: range.location + skipped, length: range.length - skipped)
    }
}
