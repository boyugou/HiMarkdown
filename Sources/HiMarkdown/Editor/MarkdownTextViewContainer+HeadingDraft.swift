import AppKit
import MarkdownRender

/// A bare # is still text. Once a space commits the heading, the next
/// character and any input-method candidates belong at the title origin.
struct MarkdownHeadingDraft {
    let level: Int
    let marker: NSRange
    let font: NSFont
    let color: NSColor
    let paragraph: NSParagraphStyle

    var placeholder: String { String(format: L("Heading %d"), level) }

    var typingAttributes: [NSAttributedString.Key: Any] {
        [.font: font, .paragraphStyle: paragraph, .foregroundColor: color]
    }
}

private extension NSAttributedString.Key {
    static let headingDraftLevel = Self("HiMarkdownHeadingDraftLevel")
}

extension MarkdownTextViewContainer {
    func headingPrefixChanged(at location: Int) -> Bool {
        let storage = sourceTextStorage
        guard location > 0, location <= storage.length else { return false }
        let index = location - 1
        switch storage.character(at: index) {
        case 0x20, 0x09:
            return index > 0 && storage.character(at: index - 1) == 0x23
        case 0x23:
            return storage.attribute(.headingDraftLevel, at: index, effectiveRange: nil) != nil
        default:
            return false
        }
    }

    func presentHeadingDraft(in ranges: [NSRange]) {
        guard !sourceCodeMode, !renderSettings.revealsSimpleBlockMarkupOnFocus,
              ranges.count == 1, let caret = ranges.first, caret.length == 0, !textView.hasMarkedText() else { return }
        let storage = sourceTextStorage
        let end = caret.location
        guard end >= 2, end <= storage.length, end == storage.length || storage.isSourceLineBreak(at: end),
              storage.character(at: end - 1) == 0x20 || storage.character(at: end - 1) == 0x09,
              let (level, marker) = renderer.headingPrefix(endingAt: end, in: storage)
        else { return }
        let start = end - level - 1
        let lineStart = storage.lineStart(containing: start)
        guard marker.location >= lineStart, storage.character(at: start) == 0x23 else { return }
        let paragraph = storage.attribute(
            .paragraphStyle, at: start, effectiveRange: nil
        ) as? NSParagraphStyle ?? .default
        let style = paragraph.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
        style.lineHeightMultiple = renderer.headingLineHeightMultiple
        style.maximumLineHeight = 0
        let font = renderer.headingFont(forLevel: level)
        let width = ("#" as NSString).size(withAttributes: [.font: font]).width
        storage.beginEditing()
        storage.addAttribute(
            .paragraphStyle,
            value: style,
            range: NSRange(location: lineStart, length: end - lineStart)
        )
        storage.addAttributes([
            .headingDraftLevel: level, .hiMarkdownFrozenBlockMarkup: true,
            .font: NSFont.systemFont(ofSize: MarkdownAttributeRenderer.concealedMarkupFontSize),
            .foregroundColor: NSColor.clear
        ], range: marker)
        // Retain real font metrics on one glyph, with no horizontal advance.
        storage.addAttributes([.font: font, .kern: -width], range: NSRange(location: start, length: 1))
        storage.endEditing()
    }

    func headingDraft(at location: Int) -> MarkdownHeadingDraft? {
        let storage = sourceTextStorage
        guard location > 0, location <= storage.length,
              storage.character(at: location - 1) == 0x20 || storage.character(at: location - 1) == 0x09,
              let level = storage.attribute(.headingDraftLevel, at: location - 1, effectiveRange: nil) as? Int,
              (1...6).contains(level), location > level else { return nil }
        let marker = NSRange(location: location - level - 1, length: level + 1)
        guard let font = storage.attribute(.font, at: marker.location, effectiveRange: nil) as? NSFont,
              let style = storage.attribute(
                  .paragraphStyle,
                  at: marker.location,
                  effectiveRange: nil
              ) as? NSParagraphStyle
        else { return nil }
        return MarkdownHeadingDraft(
            level: level, marker: marker, font: font, color: renderSettings.palette.color(.heading), paragraph: style
        )
    }
}

extension MarkdownTextView {
    func drawHeadingDraft() {
        let caret = selectedRange()
        guard caret.length == 0, let container = markdownContainer,
              let draft = container.headingDraft(at: caret.location), !hasMarkedText(),
              let layoutManager,
              let glyph = renderableGlyphRange(forCharacterRange: draft.marker)?.location else { return }
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let location = layoutManager.location(forGlyphAt: glyph)
        let origin = NSPoint(
            x: textContainerOrigin.x + line.minX + location.x + 2,
            y: textContainerOrigin.y + line.minY + location.y - layoutManager.defaultBaselineOffset(for: draft.font)
        )
        draft.placeholder.draw(
            at: origin, withAttributes: [.font: draft.font, .foregroundColor: placeholderDrawingColor]
        )
    }
}
