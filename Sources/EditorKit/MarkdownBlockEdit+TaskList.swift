import Foundation
import MarkdownCore

public extension MarkdownBlockEditor {
    static func taskListCompletionEdit(text: String, characterLocation: Int) -> MarkdownBlockEdit? {
        taskListCompletionEdit(text: text, characterLocation: characterLocation, requiresCheckboxHit: true)
    }

    static func taskListCompletionEditOnLine(text: String, characterLocation: Int) -> MarkdownBlockEdit? {
        taskListCompletionEdit(text: text, characterLocation: characterLocation, requiresCheckboxHit: false)
    }

    private static func taskListCompletionEdit(
        text: String,
        characterLocation: Int,
        requiresCheckboxHit: Bool
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard characterLocation >= 0,
              characterLocation <= source.length else {
            return nil
        }

        let lineRange = source.lineRange(
            for: NSRange(location: min(characterLocation, max(0, source.length - 1)), length: 0)
        )
        let contentRange = lineContentRange(in: source, lineRange: lineRange)
        let line = source.substring(with: contentRange)
        guard let marker = MarkdownBlockMarkerParser.taskListCheckbox(in: line) else {
            return nil
        }

        let checkboxRange = NSRange(
            location: contentRange.location + marker.checkboxRange.location,
            length: marker.checkboxRange.length
        )
        guard !requiresCheckboxHit || NSLocationInRange(characterLocation, checkboxRange) else {
            return nil
        }

        let stateRange = NSRange(
            location: contentRange.location + marker.stateRange.location,
            length: marker.stateRange.length
        )
        let nextState = marker.isCompleted ? " " : "x"

        return MarkdownBlockEdit(
            replacementRange: stateRange,
            replacementString: nextState,
            selectedRangeAfterEdit: NSRange(location: stateRange.location, length: 0)
        )
    }
}
