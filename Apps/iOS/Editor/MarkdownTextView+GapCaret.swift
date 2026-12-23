import MarkdownRender
import UIKit

/// The empty line between two blocks is their distance on the page. It has no caret of its own: a
/// tap on it means the nearer line, and a caret that moves into it goes on to the next one. Text
/// typed there would join the paragraphs above and below.
extension MarkdownTextView {
    override func closestPosition(to point: CGPoint) -> UITextPosition? {
        let closest = super.closestPosition(to: point)
        guard let closest, let gap = gap(at: offset(from: beginningOfDocument, to: closest)) else { return closest }
        let line = layoutManager.lineFragmentRect(
            forGlyphAt: layoutManager.glyphIndexForCharacter(at: gap.line.location), effectiveRange: nil
        ).offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
        let isAbove = point.y < line.midY
        let neighbor = CGPoint(x: point.x, y: isAbove ? line.minY - 1 : line.maxY + 1)
        if let position = super.closestPosition(to: neighbor),
           self.gap(at: offset(from: beginningOfDocument, to: position)) == nil {
            return position
        }
        return self.position(from: beginningOfDocument, offset: isAbove ? gap.endOfLineAbove : NSMaxRange(gap.line))
    }

    /// Arrow keys can put the caret into a gap. A caret that has not moved stays where it is: the
    /// text of its line may just have been deleted.
    func moveCaretOutOfGap() {
        let caret = selectedRange
        defer { lastCaretLocation = selectedRange.location }
        guard caret.length == 0, caret.location != lastCaretLocation, let gap = gap(at: caret.location) else { return }
        let target = lastCaretLocation > caret.location ? gap.endOfLineAbove : NSMaxRange(gap.line)
        selectedRange = NSRange(location: target, length: 0)
    }

    /// The gap that holds the caret position `location`.
    func gap(at location: Int) -> (line: NSRange, endOfLineAbove: Int)? {
        guard location >= 0, location < textStorage.length,
              textStorage.attribute(.hiMarkdownParagraphSeparatorBlank, at: location, effectiveRange: nil) != nil
        else { return nil }
        let source = textStorage.string as NSString
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        // After the deletion of a line break, the end of a line of text holds the line break of the
        // gap until the next render.
        guard line.location > 0,
              source.rangeOfCharacter(from: .whitespacesAndNewlines.inverted, range: line).location == NSNotFound
        else { return nil }
        var end = 0
        source.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: line.location - 1, length: 0))
        return (line, end)
    }
}
