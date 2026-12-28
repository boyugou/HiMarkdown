import AppKit
import MarkdownRender
import PlatformKit

extension MarkdownTextView {
    /// Paints the color behind highlights, inline code and keys.
    func drawTextFills(in dirtyRect: NSRect) {
        guard let range = visibleCharacterRange(for: dirtyRect) else { return }
        let codeFill = markdownContainer?.renderSettings.palette.inlineCodeFill ?? .quaternaryLabelColor
        for key in NSAttributedString.Key.hiMarkdownTextFills {
            enumerateTextFills(key, in: range) { value, fill in
                guard fill.intersects(dirtyRect) else { return }
                (value as? NSColor ?? codeFill).setFill()
                NSBezierPath(roundedRect: fill, xRadius: CornerRadius.mark, yRadius: CornerRadius.mark).fill()
            }
        }
    }

    /// Redraws every fill behind text in `characterRange`. A partial restyle redraws only the
    /// edited line, and a fill can reach below it.
    @discardableResult
    func invalidateTextFills(intersectingCharacterRange characterRange: NSRange) -> Bool {
        guard let textStorage else { return false }
        let range = NSIntersectionRange(characterRange, NSRange(location: 0, length: textStorage.length))
        var found = false
        for key in NSAttributedString.Key.hiMarkdownTextFills {
            enumerateTextFills(key, in: range) { _, fill in
                found = true
                setNeedsDisplay(fill.insetBy(dx: -2, dy: -2))
            }
        }
        return found
    }

    private func enumerateTextFills(
        _ key: NSAttributedString.Key, in range: NSRange, visit: (_ value: Any, _ fill: NSRect) -> Void
    ) {
        guard range.length > 0, let textStorage, let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        textStorage.enumerateAttribute(key, in: range) { value, run, _ in
            guard let value else { return }
            for fill in layoutManager.textFills(behind: run, in: textContainer) {
                visit(value, fill.offsetBy(dx: origin.x, dy: origin.y))
            }
        }
    }
}
