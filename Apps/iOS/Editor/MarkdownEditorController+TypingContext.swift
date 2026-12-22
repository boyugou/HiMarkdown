import Foundation
import MarkdownCore

extension MarkdownEditorController {
    enum TypingRegion { case codeBlock, inlineCode, math }

    /// Matches the caret or the preceding source character, including the
    /// trailing edge where the user can still be typing in the construct.
    func typingRegion(at location: Int) -> TypingRegion? {
        guard location >= 0, location <= textView.textStorage.length else { return nil }
        let parsed = parseCache.current()
        let caret = NSRange(location: location, length: 0)
        // While a native transaction is open, current() may describe a newer
        // snapshot than the last installed index.
        let index = textView.textStorage.editedMask.contains(.editedCharacters) ? nil : parseCache.renderIndex
        func touches(_ range: NSRange) -> Bool {
            range.location <= location && location <= NSMaxRange(range)
        }

        let blocks = parsed.sourceOrderedBlocks
        let blockCandidates = index?.blockIndex.candidateIndices(touching: caret) ?? blocks.indices
        for i in blockCandidates where touches(blocks[i].sourceRange) {
            switch blocks[i].kind {
            case .fencedCodeBlock, .fencedCodeDelimiter, .indentedCodeBlock: return .codeBlock
            case .mathBlock, .mathBlockDelimiter: return .math
            default: if blocks[i].quotedCodeRanges.contains(where: touches) { return .codeBlock }
            }
        }
        let spans = parsed.sourceOrderedSpans
        let spanCandidates = index?.spanIndex.candidateIndices(touching: caret) ?? spans.indices
        for i in spanCandidates where touches(spans[i].sourceRange) {
            switch spans[i].kind {
            case .code: return .inlineCode
            case .inlineMath: return .math
            default: continue
            }
        }
        return nil
    }

    /// Whether `location` sits inside a leading front-matter block — verbatim
    /// metadata that structured Return continuations and list/task toggles must
    /// not rewrite as Markdown. Mirrors the macOS `locationIsInLeadingFrontMatter`.
    func locationIsInLeadingFrontMatter(_ location: Int, in source: String) -> Bool {
        let end = MarkdownFrontMatter.leadingBlockEnd(in: source as NSString)
        return end > 0 && location < end
    }
}
