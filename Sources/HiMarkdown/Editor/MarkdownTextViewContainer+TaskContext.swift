import AppKit

extension MarkdownTextViewContainer {
    func updateTaskContextAvailabilityForCurrentSelection() {
        guard let selectedRange = singleSelectedRange() else {
            updateTaskContextAvailability(false)
            return
        }

        updateTaskContextAvailability(isTaskContextAvailable(at: selectedRange.location))
    }

    func refreshTaskContextAfterRendering() {
        let available = singleSelectedRange().map { isTaskContextAvailable(at: $0.location) } ?? false
        guard taskContextAvailable != available else { return }
        DispatchQueue.main.async { [weak self] in self?.updateTaskContextAvailabilityForCurrentSelection() }
    }

    func isTaskContextAvailable(at characterLocation: Int) -> Bool {
        let text = textView.string
        guard let marker = MarkdownBlockEditor.taskMarker(onLineAt: characterLocation, in: text as NSString) else { return false }
        if !sourceCodeMode {
            return textView.textStorage?.attribute(.hiMarkdownCheckboxGlyph, at: marker.checkboxRange.location,
                                                  effectiveRange: nil) != nil
        }
        guard lastRenderedTextVersion == textVersion, let document = lastRenderedDocument else { return false }
        return !document.overlapsLiteralSource(marker.checkboxRange)
    }
}
