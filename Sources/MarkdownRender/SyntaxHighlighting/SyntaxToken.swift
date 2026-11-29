import Foundation
import PlatformKit
import MarkdownCore

/// A tokenized fragment of source inside a fenced code block.
///
/// `range` is measured **relative to the code-block content string** the
/// tokenizer was handed — not the full document. Callers responsible for
/// applying attributes must translate it into an absolute document range by
/// adding the block's `contentRange.location`.
public struct SyntaxToken: Equatable {
    /// Categories the renderer's `SyntaxTheme` knows how to color. Anything
    /// the tokenizer does not classify is simply not emitted, and the default
    /// monospaced code-block styling shows through.
    public enum Kind: String, Equatable, CaseIterable {
        case keyword
        case string
        case number
        case comment
        case identifier
        case type
        case attribute
        case punctuation
    }

    public let range: NSRange
    public let kind: Kind

    public init(range: NSRange, kind: Kind) {
        self.range = range
        self.kind = kind
    }
}
