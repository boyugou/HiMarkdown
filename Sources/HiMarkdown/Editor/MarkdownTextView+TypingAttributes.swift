import AppKit
import MarkdownRender

extension MarkdownTextView {
    /// The selection can move between two renders. Take the style from
    /// the actual insertion site, even for the first character of a burst.
    func prepareForNativeTyping(replacing range: NSRange) {
        guard !isPerformingPaste, !hasMarkedText(), markdownContainer?.isApplyingStructuredEdit == false else { return }
        let target = range.location == NSNotFound ? selectedRange() : range
        guard let style = typingStyle(for: target) else { return }
        if !(typingAttributes as NSDictionary).isEqual(to: style) { typingAttributes = style }
    }

    /// Both native keystrokes and each candidate update use the plain text
    /// view's typing attributes. Match the text under the caret without copying hidden syntax, links or
    /// drawing attributes onto the input method's provisional string.
    func typingStyle(for range: NSRange) -> [NSAttributedString.Key: Any]? {
        guard let container = markdownContainer,
              (0...container.sourceTextStorage.length).contains(range.location) else { return nil }
        let storage = container.sourceTextStorage
        let start = range.location
        // A jump and the next keystroke can arrive in the same frame, while
        // a newly active closing delimiter is still concealed. Resolve that
        // selection before the input method takes ownership of its draft.
        if !container.sourceCodeMode, !hasMarkedText(), !container.isApplyingStructuredEdit,
           start > 0, range.length == 0, start == selectedRange().location,
           container.lastRenderedSnapshot?.activeRanges.first != range,
           isConcealedMarkup(at: start - 1), frozenBlockMarkupRange(at: start - 1) == nil {
            container.applyMarkdownRendering(preservingSelection: true)
        }
        if let draft = container.headingDraft(at: start) { return draft.typingAttributes }
        if !container.sourceCodeMode, range.length == 0,
           let prose = MarkdownAttributeRenderer.proseAfterInline(at: start, in: storage) { return prose }
        let followsText = start > 0 && !storage.isSourceLineBreak(at: start - 1)
        // An empty final paragraph has no glyph. Its typing attributes already
        // carry the paragraph spacing chosen by the renderer.
        if !followsText, start == storage.length { return nil }
        let left = followsText ? start - 1 : -1
        let neighbors = range.length == 0 ? [left, start] : [start, left]
        for index in neighbors where index >= 0 && index < storage.length {
            let attrs = storage.attributes(at: index, effectiveRange: nil)
            guard let font = attrs[.font] as? NSFont, font.pointSize > 1,
                  attrs[.hiMarkdownFrozenBlockMarkup] == nil,
                  attrs[.hiMarkdownGeneratedBlockLine] == nil, attrs[.hiMarkdownRenderedTable] == nil,
                  attrs[.hiMarkdownInlineImageGlyph] == nil, attrs[.hiMarkdownBlockImageGlyph] == nil,
                  attrs[.attachment] == nil else { continue }
            var style: [NSAttributedString.Key: Any] = [.font: font]
            style[.paragraphStyle] = attrs[.paragraphStyle]
            style[.foregroundColor] = attrs[.foregroundColor]
            style[.baselineOffset] = attrs[.baselineOffset]
            return style
        }
        return container.sourceCodeMode
            ? container.renderer.sourceTypingAttributes(gutterWidth: 0)
            : container.renderer.bodyTypingAttributes
    }
}
