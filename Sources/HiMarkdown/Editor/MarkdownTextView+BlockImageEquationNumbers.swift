import AppKit

extension MarkdownTextView {
    func drawEquationNumber(
        _ number: Int,
        glyph: MarkdownBlockImageGlyph,
        beside drawRect: NSRect,
        textContainer: NSTextContainer
    ) {
        let rightEdge = textContainerOrigin.x + textContainer.size.width - MarkdownBlockMetrics.columnMargin
        let label = "(\(number))" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .regular),
            .foregroundColor: glyph.equationNumberColor ?? NSColor.secondaryLabelColor
        ]
        let size = label.size(withAttributes: attrs)
        label.draw(at: NSPoint(x: rightEdge - size.width, y: drawRect.midY - size.height / 2), withAttributes: attrs)
    }
}
