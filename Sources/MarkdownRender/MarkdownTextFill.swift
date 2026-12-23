import PlatformKit

public extension NSAttributedString.Key {
    /// Marks highlighted text. The value is the color behind it.
    static let hiMarkdownHighlight = NSAttributedString.Key("HiMarkdownHighlight")
    /// Marks inline code.
    static let hiMarkdownInlineCode = NSAttributedString.Key("HiMarkdownInlineCode")
    /// Marks a `<kbd>` or `<samp>`, which looks like inline code and holds Markdown.
    static let hiMarkdownKeyBadge = NSAttributedString.Key("HiMarkdownKeyBadge")
    /// The markers of text with a color behind it, in the order in which the colors are drawn.
    static let hiMarkdownTextFills: [NSAttributedString.Key] = [
        .hiMarkdownHighlight, .hiMarkdownInlineCode, .hiMarkdownKeyBadge
    ]
}

public extension NSLayoutManager {
    /// The areas behind the words in `characters`, one for each line, in container coordinates.
    ///
    /// They follow the size of the text and not the height of its line, which also holds the line
    /// spacing above the words and any picture beside them.
    func textFills(behind characters: NSRange, in container: NSTextContainer) -> [CGRect] {
        guard let textStorage else { return [] }
        let known = NSIntersectionRange(characters, NSRange(location: 0, length: textStorage.length))
        guard known.length > 0 else { return [] }
        let source = textStorage.string as NSString
        var fills: [CGRect] = []
        enumerateLineFragments(
            forGlyphRange: glyphRange(forCharacterRange: known, actualCharacterRange: nil)
        ) { line, used, _, glyphs, _ in
            let onLine = self.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            var words = NSIntersectionRange(known, onLine)
            if NSMaxRange(words) == NSMaxRange(onLine) {
                // A space or a line break at the end of a line has no visible width.
                while words.length > 0, source.character(at: NSMaxRange(words) - 1).isSpaceOrLineBreak {
                    words.length -= 1
                }
            }
            guard words.length > 0, let extent = textStorage.visibleExtent(in: words) else { return }
            let across = self.boundingRect(
                forGlyphRange: self.glyphRange(forCharacterRange: words, actualCharacterRange: nil), in: container
            )
            let glyph = self.glyphIndexForCharacter(at: extent.location)
            let baseline = line.minY + self.location(forGlyphAt: glyph).y
            // Fills on lines close to each other must not overlap.
            let space = min(1.5, max(0, (used.height - extent.ascent - extent.descent) / 2))
            let fill = CGRect(
                x: across.minX - 1, y: baseline - extent.ascent - space,
                width: across.width + 2, height: extent.ascent + extent.descent + 2 * space
            )
            // While layout is still resolving, a rect can have no finite place.
            guard fill.minX.isFinite, fill.minY.isFinite, fill.width.isFinite else { return }
            fills.append(fill)
        }
        return fills
    }
}

private extension NSTextStorage {
    /// How far the visible content of `range` reaches above and below its baseline, and where its
    /// largest text starts. Concealed Markdown has almost no size.
    func visibleExtent(in range: NSRange) -> (location: Int, ascent: CGFloat, descent: CGFloat)? {
        var place: Int?
        var textSize: CGFloat = 0, ascent: CGFloat = 0, descent: CGFloat = 0
        enumerateAttributes(in: range) { attributes, run, _ in
            guard attributes[.hiMarkdownImagePreview] == nil else { return }
            if let picture = attributes[.hiMarkdownInlineImageGlyph] as? MarkdownInlineImageGlyph {
                place = place ?? run.location
                ascent = max(ascent, picture.drawSize.height + picture.baselineOffset)
                descent = max(descent, -picture.baselineOffset)
            } else if let size = (attributes[.font] as? PlatformFont)?.pointSize, size > max(1, textSize) {
                place = run.location
                textSize = size
                // The proportions of the system fonts. Those of a fallback font would make a line
                // of Chinese taller than the English one below it.
                ascent = max(ascent, size * 0.95)
                descent = max(descent, size * 0.25)
            }
        }
        return place.map { ($0, ascent, descent) }
    }
}

private extension unichar {
    var isSpaceOrLineBreak: Bool {
        Unicode.Scalar(self).map(CharacterSet.whitespacesAndNewlines.contains) ?? false
    }
}
