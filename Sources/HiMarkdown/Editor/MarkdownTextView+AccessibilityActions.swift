import AppKit

extension MarkdownTextView {
    /// VoiceOver custom action: toggles the caret line's task checkbox. The
    /// drawn checkbox is an overlay on concealed text and invisible to
    /// accessibility; this surfaces the toggle without requiring a mouse
    /// click on the glyph.
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard markdownContainer != nil else { return nil }
        return [NSAccessibilityCustomAction(
            name: L("Toggle Task Completion")
        ) { [weak self] in
            guard let self, let container = self.markdownContainer else { return false }
            return container.toggleTaskListCompletionOnCurrentLine(at: self.selectedRange().location)
        }]
    }
}
