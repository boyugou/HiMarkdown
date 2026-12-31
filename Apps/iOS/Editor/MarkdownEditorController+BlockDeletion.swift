import EditorKit
import MarkdownCore
import MarkdownRender
import UIKit

extension MarkdownEditorController {
    /// Applies the shared rules for deleting next to a table, image, rule or
    /// fenced block. UIKit proposes a source range instead of naming a command,
    /// so the direction comes from where that range sits beside the caret.
    func handleRenderedBlockDeletion(_ deletion: NSRange, in source: NSString) -> Bool {
        let selection = textView.selectedRange
        guard deletion.length > 0, MarkdownSelectionRangeValidator.isValid(deletion, in: source) else { return false }
        let forward = selection.length == 0 && deletion.location == selection.location
        guard selection.length > 0 ? deletion == selection : forward || NSMaxRange(deletion) == selection.location
        else { return false }
        let spansSeveral = selection.length == 0 && deletion.length > 1
            && source.rangeOfComposedCharacterSequence(at: deletion.location) != deletion

        if !hasCurrentRenderedSource { applyRendering(preservingSelection: true) }
        let blocks = parseCache.current().sourceOrderedBlocks
        let storage = textView.textStorage
        let action = MarkdownRenderedBlockDeletion.action(
            in: source, selection: selection, forward: forward, crossesBlankLines: spansSeveral,
            presentation: .init(
                fencedBlock: {
                    MarkdownFencedBlockDeletion.blockRange(
                        at: $0, matching: $1, source: source, sourceOrderedBlocks: blocks
                    )
                },
                renderedBlock: { Self.renderedBlockRange(at: $0, in: storage) },
                image: { MarkdownRenderedBlockDeletion.drawnImageRange(at: $0, in: storage) }
            )
        )
        switch action {
        case .select(let block):
            guard !spansSeveral || reaches(block, with: deletion, forward: forward, in: source) else { return false }
            textView.selectedRange = block
        case .remove(let edit):
            apply(edit)
        case nil:
            return false
        }
        return true
    }

    /// A word or line delete can stop short of the block, or only remove the
    /// blank line beside it. Neither changes the block.
    private func reaches(_ block: NSRange, with deletion: NSRange, forward: Bool, in source: NSString) -> Bool {
        let lines = source.lineRange(for: block)
        guard forward ? NSMaxRange(deletion) >= lines.location : deletion.location < NSMaxRange(lines) else {
            return false
        }
        if NSIntersectionRange(deletion, block).length > 0 { return true }
        let caret = textView.selectedRange.location
        let line = source.lineRange(for: textView.selectedRange)
        if forward { return caret > line.location }
        let retained = NSRange(location: caret, length: NSMaxRange(line) - caret)
        return source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, range: retained)
            .location != NSNotFound
    }

    private static func renderedBlockRange(at location: Int, in storage: NSTextStorage) -> NSRange? {
        guard (0..<storage.length).contains(location) else { return nil }
        let source = storage.string as NSString
        if storage.attribute(.hiMarkdownGeneratedBlockLine, at: location, effectiveRange: nil) != nil {
            let line = source.lineRange(for: NSRange(location: location, length: 0))
            return MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
        }
        guard storage.attribute(.hiMarkdownRenderedTable, at: location, effectiveRange: nil) != nil else { return nil }
        var table = NSRange()
        _ = storage.attribute(
            .hiMarkdownRenderedTable, at: location, longestEffectiveRange: &table,
            in: NSRange(location: 0, length: storage.length)
        )
        return table
    }
}
