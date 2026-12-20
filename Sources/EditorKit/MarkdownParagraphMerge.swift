import Foundation
import MarkdownCore

/// Backspace at the very start of a prose paragraph that follows another prose
/// paragraph across a blank line collapses the blank-line separator in one
/// press, merging the two paragraphs into one.
///
/// This is the inverse of the paragraph-break Return
/// (`MarkdownBlockEditor.paragraphBreakReturnEdit`), which inserts `\n\n`: a
/// single Return starts a new paragraph, so a single Backspace at that
/// paragraph's start should undo it, rather than the two presses that
/// per-character deletion of the two newlines would take.
///
/// The merge fires only at a paragraph-to-paragraph boundary. Headings, list
/// items, blockquotes, code, math, and tables keep the default single-character
/// Backspace: their own boundaries carry markup whose collapse is ambiguous,
/// and several have dedicated Backspace handlers that run first.
public enum MarkdownParagraphMerge {
    /// The edit that merges the paragraph starting at `caretLocation` onto the
    /// nearest preceding paragraph, or nil when the caret is not at the start of
    /// a prose paragraph whose nearest preceding non-blank block is also a prose
    /// paragraph. `blocks` is the parsed block model for `source`. Only blank
    /// blocks may sit between the two paragraphs, and the removed span must be
    /// whitespace-only — a guard against an unexpected block model ever deleting
    /// real text.
    public static func backwardDeletionEdit(
        blocks: [MarkdownBlock],
        source: String,
        caretLocation: Int
    ) -> MarkdownBlockEdit? {
        let ns = source as NSString
        guard caretLocation > 0, caretLocation <= ns.length else { return nil }

        let sorted = MarkdownReparseWindowPlanner.sourceOrderedBlocks(blocks)

        // The caret must sit on the first character of a paragraph block, and
        // that line must be pure prose (a fenced code block emits an inner
        // paragraph too — the containment check rejects it).
        guard let currentIndex = sorted.firstIndex(where: {
            $0.kind == .paragraph && $0.sourceRange.location == caretLocation
        }), lineIsPureProse(at: caretLocation, blocks: sorted, source: ns) else {
            return nil
        }

        // The paragraphs must be separated by a blank line — the merge is the
        // inverse of the paragraph-break Return, which inserts `\n\n`. A single
        // newline is a soft break the parser already splits into adjacent
        // paragraph blocks; deleting it is plain per-character Backspace, so
        // leave that to the default path (no blank block immediately above).
        guard currentIndex > 0, sorted[currentIndex - 1].kind == .blank else { return nil }

        // Walk back over blank blocks to the nearest content block; it must be a
        // pure-prose paragraph for the merge to be unambiguous.
        var priorIndex = currentIndex - 1
        while priorIndex >= 0, sorted[priorIndex].kind == .blank {
            priorIndex -= 1
        }
        guard priorIndex >= 0,
              sorted[priorIndex].kind == .paragraph,
              lineIsPureProse(at: sorted[priorIndex].sourceRange.location, blocks: sorted, source: ns) else {
            return nil
        }

        let deletionStart = NSMaxRange(sorted[priorIndex].sourceRange)
        guard deletionStart < caretLocation else { return nil }

        let deletionRange = NSRange(location: deletionStart, length: caretLocation - deletionStart)
        let removed = ns.substring(with: deletionRange)
        guard removed.allSatisfy(\.isWhitespace), removed.contains(where: \.isNewline) else {
            return nil
        }

        return MarkdownBlockEdit(
            replacementRange: deletionRange,
            replacementString: "",
            selectedRangeAfterEdit: NSRange(location: deletionStart, length: 0)
        )
    }

    /// The forward twin of `backwardDeletionEdit`: forward-delete with the
    /// caret at the END of a prose paragraph's text, followed by a blank-line
    /// separator and another prose paragraph, removes the whole separator in
    /// one press. Without it fn-delete ate one newline of the separator —
    /// visually nothing in rendered mode, where the blank line collapses into
    /// paragraph spacing either way.
    public static func forwardDeletionEdit(
        blocks: [MarkdownBlock],
        source: String,
        caretLocation: Int
    ) -> MarkdownBlockEdit? {
        let ns = source as NSString
        guard caretLocation > 0, caretLocation < ns.length else { return nil }

        // The caret must sit at the end of a line's CONTENT: the next
        // character is the line break, the previous one is not (a caret on a
        // blank line keeps default per-character deletion).
        let next = ns.character(at: caretLocation)
        guard next == 0x0A || next == 0x0D else { return nil }
        let previous = ns.character(at: caretLocation - 1)
        guard previous != 0x0A, previous != 0x0D else { return nil }

        let sorted = MarkdownReparseWindowPlanner.sourceOrderedBlocks(blocks)
        guard lineIsPureProse(at: caretLocation, blocks: sorted, source: ns) else { return nil }

        // The nearest following content block (anything between is blank by
        // construction) must be a pure-prose paragraph.
        guard let nextBlock = sorted.first(where: {
                  $0.sourceRange.location > caretLocation && $0.kind != .blank
              }),
              nextBlock.kind == .paragraph,
              lineIsPureProse(at: nextBlock.sourceRange.location, blocks: sorted, source: ns) else {
            return nil
        }

        // Whitespace-only span with at least two line breaks: a single break
        // is a soft-break boundary the default per-character delete handles.
        let deletionRange = NSRange(location: caretLocation, length: nextBlock.sourceRange.location - caretLocation)
        let removed = ns.substring(with: deletionRange)
        guard removed.allSatisfy(\.isWhitespace), removed.filter(\.isNewline).count >= 2 else {
            return nil
        }

        return MarkdownBlockEdit(
            replacementRange: deletionRange,
            replacementString: "",
            selectedRangeAfterEdit: NSRange(location: caretLocation, length: 0)
        )
    }

    /// Whether the line containing `location` is covered only by paragraph and
    /// blank blocks. Any overlapping container (code, math, table, quote, list,
    /// front matter, raw HTML, …) makes the line non-prose even when an inner
    /// paragraph also covers it, mirroring the Return-side prose gate.
    private static func lineIsPureProse(at location: Int, blocks: [MarkdownBlock], source: NSString) -> Bool {
        guard location >= 0, location <= source.length else { return false }
        let probe = min(location, max(0, source.length - 1))
        let lineStart = source.lineRange(for: NSRange(location: probe, length: 0)).location
        var sawParagraph = false
        for block in blocks where NSLocationInRange(lineStart, block.sourceRange) {
            switch block.kind {
            case .paragraph:
                sawParagraph = true
            case .blank:
                continue
            default:
                return false
            }
        }
        return sawParagraph
    }
}
