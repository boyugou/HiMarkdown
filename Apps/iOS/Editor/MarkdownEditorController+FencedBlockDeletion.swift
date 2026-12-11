import UIKit
import EditorKit
import MarkdownCore

extension MarkdownEditorController {
    func selectFencedBlockBeforeDeleting(_ deletion: NSRange, in source: NSString) -> Bool {
        let selection = textView.selectedRange
        guard deletion.length > 0, selection.length == 0,
              MarkdownSelectionRangeValidator.isValid(deletion, in: source) else { return false }
        let caret = selection.location
        let forward = deletion.location == caret
        guard forward || NSMaxRange(deletion) == caret else { return false }
        let crossesBlankLines = deletion.length > 1 && source.substring(with: deletion) != "\r\n"
        guard let marker = MarkdownFencedBlockDeletion.adjacentMarker(
            in: source, caret: caret, forward: forward, crossesBlankLines: crossesBlankLines
        ), let block = MarkdownFencedBlockDeletion.blockRange(
            at: marker, opening: forward, source: source, sourceOrderedBlocks: parseCache.current().sourceOrderedBlocks
        ), forward ? caret < block.location : NSMaxRange(block) < caret else { return false }

        let fenceLine = source.lineRange(for: NSRange(location: marker, length: 0))
        guard forward ? NSMaxRange(deletion) >= fenceLine.location : deletion.location < NSMaxRange(fenceLine) else {
            return false
        }
        if !NSLocationInRange(marker, deletion) {
            let editedLine = source.lineRange(for: selection)
            let retained = forward
                ? NSRange(location: editedLine.location, length: caret - editedLine.location)
                : NSRange(location: caret, length: NSMaxRange(editedLine) - caret)
            guard source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, range: retained).location != NSNotFound else {
                return false
            }
        }
        textView.selectedRange = block
        return true
    }
}
