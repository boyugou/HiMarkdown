import MarkdownRender
import UIKit

extension MarkdownTextView {
    /// Draws the dimmed prompt where typing will begin: at the text origin when the
    /// document is empty, after the heading marker when a new note waits for its title.
    func drawPlaceholderIfNeeded() {
        guard isEditable else { return }
        if textStorage.length > 0 { drawTitlePlaceholderIfNeeded(); return }
        guard let placeholderText, !placeholderText.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: bodyFontSize),
            .foregroundColor: UIColor.placeholderText
        ]
        let origin = CGPoint(
            x: textContainerInset.left + textContainer.lineFragmentPadding,
            y: textContainerInset.top
        )
        (placeholderText as NSString).draw(at: origin, withAttributes: attributes)
    }

    var isWaitingForTitle: Bool {
        textStorage.length <= 3 && ["# ", "# \n"].contains(textStorage.string)
    }

    private func drawTitlePlaceholderIfNeeded() {
        guard isWaitingForTitle, markedTextRange == nil else { return }
        let font = textStorage.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
            ?? .systemFont(ofSize: bodyFontSize)
        let line = layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        let baseline = textContainerInset.top + line.minY + layoutManager.location(forGlyphAt: 0).y
        let caret = layoutManager.boundingRect(forGlyphRange: NSRange(location: 1, length: 1), in: textContainer)
        let title = NSLocalizedString("Title", comment: "Prompt in a new note") as NSString
        title.draw(
            at: CGPoint(x: textContainerInset.left + caret.maxX + 2, y: baseline - font.ascender),
            withAttributes: [.font: font, .foregroundColor: UIColor.placeholderText]
        )
    }
}
