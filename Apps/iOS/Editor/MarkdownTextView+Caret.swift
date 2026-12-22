import UIKit

extension MarkdownTextView {
    /// The vertical extent of the text beside the caret, in view coordinates.
    /// UIKit's caret is as tall as the line fragment, which includes the space
    /// before and after a paragraph. Nil on a line that shows no text, such as
    /// the line that holds a drawn table.
    func caretTextBand(at offset: Int, lineAround y: CGFloat) -> ClosedRange<CGFloat>? {
        let length = textStorage.length
        let extraLine = layoutManager.extraLineFragmentRect
        if offset == length, extraLine.height > 0 {
            return emptyLastLineBand(extraLine)
        }
        // At a soft wrap the caret can be on either of two lines.
        for index in [offset, offset - 1] where index >= 0 && index < length {
            let glyph = layoutManager.glyphIndexForCharacter(at: index)
            var glyphs = NSRange()
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &glyphs)
            let top = line.minY + textContainerInset.top
            guard y >= top, y <= top + line.height else { continue }
            let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            guard !holdsDrawnBlock(characters),
                  let (textIndex, font) = visibleText(near: offset, in: characters) else { return nil }
            let baseline = top + layoutManager.location(
                forGlyphAt: layoutManager.glyphIndexForCharacter(at: textIndex)
            ).y
            return (baseline - font.ascender)...(baseline - font.descender)
        }
        return nil
    }

    private func holdsDrawnBlock(_ line: NSRange) -> Bool {
        var found = false
        textStorage.enumerateAttributes(in: line, options: .longestEffectiveRangeNotRequired) { attributes, _, stop in
            found = [.hiMarkdownBlockImageGlyph, .hiMarkdownRenderedTable, .hiMarkdownTableOfContents]
                .contains { attributes[$0] != nil }
            stop.pointee = ObjCBool(found)
        }
        return found
    }

    /// The last line of a document that ends in a line break has no glyph yet.
    /// Its text will sit at the bottom of the line.
    private func emptyLastLineBand(_ line: CGRect) -> ClosedRange<CGFloat> {
        // Until the next render, typing can still have the size of the
        // concealed line break before it.
        let typed = (typingAttributes[.font] as? UIFont).flatMap { $0.pointSize > 1 ? $0 : nil }
        let height = (typed ?? .systemFont(ofSize: bodyFontSize)).lineHeight
        let bottom = textContainerInset.top + max(line.maxY, line.minY + height)
        return (bottom - height)...bottom
    }

    /// The character whose font the caret takes: the nearest one before it on
    /// its line, or else the nearest after it. Concealed Markdown has almost no
    /// size.
    private func visibleText(near offset: Int, in line: NSRange) -> (index: Int, font: UIFont)? {
        func font(at index: Int, run: inout NSRange) -> UIFont? {
            guard let font = textStorage.attribute(.font, at: index, longestEffectiveRange: &run, in: line) as? UIFont,
                  font.pointSize > 1 else { return nil }
            return font
        }
        var run = NSRange()
        var index = min(offset, line.upperBound) - 1
        while index >= line.location {
            if let font = font(at: index, run: &run) { return (index, font) }
            index = run.location - 1
        }
        index = max(offset, line.location)
        while index < line.upperBound {
            if let font = font(at: index, run: &run) { return (index, font) }
            index = run.upperBound
        }
        return nil
    }
}
