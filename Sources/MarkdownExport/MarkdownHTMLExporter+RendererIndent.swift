import Foundation
import MarkdownCore

extension MarkdownHTMLExporter.Renderer {
    /// Drops leading space/tab characters from a range, used to strip a
    /// continuation paragraph's list indent before inline rendering.
    func trimmingLeadingWhitespace(_ range: NSRange) -> NSRange {
        let skipped = MarkdownListMarkerGeometry.leadingIndent(in: nsSource, line: range).length
        return NSRange(location: range.location + skipped, length: range.length - skipped)
    }
}
