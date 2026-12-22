import UIKit

/// Native entry points that would otherwise act on hidden Markdown source.
extension MarkdownTextView {
    override func insertText(_ text: String) {
        if selectedRange.length > 0, onReplaceSelection?(text) == true { return }
        super.insertText(text)
    }

    override func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
        if markedTextRange == nil, self.selectedRange.length > 0, markedText?.isEmpty == false {
            onBeginComposition?()
        }
        super.setMarkedText(markedText, selectedRange: selectedRange)
    }

    // MARK: - Touch and hold on a table

    /// The grid is a drawing. Native selection would put the caret into the
    /// header row's concealed pipes, far from the touched cell.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is UILongPressGestureRecognizer, gestureRecognizer !== tableLongPress,
           tableGlyphFrame(at: gestureRecognizer.location(in: self)) != nil {
            return false
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    @objc func handleTableLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onTableLongPress?(recognizer.location(in: self))
    }

    // MARK: - Find

    override func findInteraction(_ interaction: UIFindInteraction, sessionFor view: UIView) -> UIFindSession? {
        documentSearch.map { UITextSearchingFindSession(searchableObject: $0) }
            ?? super.findInteraction(interaction, sessionFor: view)
    }
}
