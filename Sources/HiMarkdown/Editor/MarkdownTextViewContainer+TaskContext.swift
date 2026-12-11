import AppKit

extension MarkdownTextViewContainer {
    func updateTaskContextAvailability(_ isAvailable: Bool) {
        guard taskContextAvailable != isAvailable else { return }
        taskContextAvailable = isAvailable
        taskContextAvailabilityChanged?(isAvailable)
    }

    func updateTaskContextAvailabilityForCurrentSelection() {
        guard let selectedRange = singleSelectedRange() else {
            updateTaskContextAvailability(false)
            return
        }

        updateTaskContextAvailability(isTaskContextAvailable(at: selectedRange.location))
    }

    func isTaskContextAvailable(at characterLocation: Int) -> Bool {
        let source = textView.string as NSString
        guard characterLocation >= 0,
              characterLocation <= source.length else {
            return false
        }

        let lineLocation = min(characterLocation, max(0, source.length - 1))
        let lineRange = source.lineRange(for: NSRange(location: lineLocation, length: 0))
        let contentRange = MarkdownBlockEditor.lineContentRange(in: source, lineRange: lineRange)
        let line = source.substring(with: contentRange)
        return MarkdownBlockMarkerParser.taskListCheckbox(in: line) != nil
    }
}
