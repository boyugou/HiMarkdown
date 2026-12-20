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

    func refreshTaskContextAfterRendering() {
        let available = singleSelectedRange().map { isTaskContextAvailable(at: $0.location) } ?? false
        guard taskContextAvailable != available else { return }
        DispatchQueue.main.async { [weak self] in self?.updateTaskContextAvailabilityForCurrentSelection() }
    }

    func isTaskContextAvailable(at characterLocation: Int) -> Bool {
        let text = textView.string
        guard let marker = MarkdownBlockEditor.taskMarker(onLineAt: characterLocation, in: text as NSString)
        else { return false }
        if !sourceCodeMode {
            return textView.textStorage?.attribute(
                .hiMarkdownCheckboxGlyph,
                at: marker.checkboxRange.location,
                effectiveRange: nil
            ) != nil
        }
        return !isLiteralTaskMarker(marker.checkboxRange)
    }

    func isLiteralTaskMarker(_ range: NSRange) -> Bool {
        let document: ParsedMarkdown
        if lastRenderedTextVersion == textVersion, let rendered = lastRenderedDocument {
            document = rendered
        } else if let cached = taskContextParse, cached.version == textVersion, cached.syntax == syntaxOptions {
            document = cached.document
        } else {
            document = renderer.parse(textView.string)
            taskContextParse = (textVersion, syntaxOptions, document)
        }
        return MarkdownBlockEditor.taskMarkerIsLiteral(range, in: document)
    }
}
