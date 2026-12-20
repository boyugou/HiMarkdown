import EditorKit
import MarkdownCore
import UIKit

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
        ) else { return false }

        let fenceLine = source.lineRange(for: NSRange(location: marker, length: 0))
        guard forward ? NSMaxRange(deletion) >= fenceLine.location : deletion.location < NSMaxRange(fenceLine) else {
            return false
        }
        if !NSLocationInRange(marker, deletion) {
            let editedLine = source.lineRange(for: selection)
            let retained = forward
                ? NSRange(location: editedLine.location, length: caret - editedLine.location)
                : NSRange(location: caret, length: NSMaxRange(editedLine) - caret)
            if forward
                ? retained.length == 0
                : source.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, range: retained)
                    .location == NSNotFound {
                return false
            }
        }
        let blocks = parseCache.current().sourceOrderedBlocks
        for opening in [forward, !forward] {
            if let block = MarkdownFencedBlockDeletion.blockRange(
                at: marker, opening: opening, source: source, sourceOrderedBlocks: blocks
            ), MarkdownFencedBlockDeletion.protectsBoundary(
                of: block,
                caret: caret,
                forward: forward,
                opening: opening
            ) {
                textView.selectedRange = block
                return true
            }
        }
        return false
    }
}
