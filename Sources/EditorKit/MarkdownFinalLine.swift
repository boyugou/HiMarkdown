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
        case .fencedCodeBlock, .mathBlock: return last?.trailingMarkupRange != nil
        default: return true
        }
    }
}
