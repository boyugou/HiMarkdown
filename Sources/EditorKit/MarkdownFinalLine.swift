import Foundation
import MarkdownCore

/// The empty line at the end of a document has no character of its own, so an
/// editor has to be told what style the text typed there will have.
public enum MarkdownFinalLine {
    /// Whether a document that ends in a line break, or is empty, continues
    /// with body text. Only a code or math block that is still open keeps its
    /// own style on the next line.
    public static func startsBodyText(after blocks: [MarkdownBlock]) -> Bool {
        let last = blocks.last { $0.kind != .fencedCodeDelimiter && $0.kind != .mathBlockDelimiter }
        switch last?.kind {
        case .fencedCodeBlock, .mathBlock:
            guard let last, last.trailingMarkupRange == nil else { return true }
            // Code without a closing fence can also end with its list item, above other text.
            return blocks.contains { $0.kind != .blank && $0.sourceRange.location >= NSMaxRange(last.sourceRange) }
        default: return true
        }
    }
}
