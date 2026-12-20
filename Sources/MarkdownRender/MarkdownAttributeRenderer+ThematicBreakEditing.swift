import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Typing prose on a rule removes the concealed rule attributes as part
    /// of that edit, so the new text is visible before the scheduled repaint.
    func needsImmediateThematicBreakExit(at location: Int, in storage: NSAttributedString) -> Bool {
        guard storage.length > 0, (0...storage.length).contains(location) else { return false }
        let left = max(0, location - 1)
        let right = min(location, storage.length - 1)
        guard storage.attribute(.hiMarkdownThematicBreakLine, at: left, effectiveRange: nil) != nil
            || storage.attribute(.hiMarkdownThematicBreakLine, at: right, effectiveRange: nil) != nil
        else { return false }
        let source = storage.string as NSString
        var start = 0
        var end = 0
        source.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: location, length: 0))
        guard start < end,
              storage.attribute(.hiMarkdownThematicBreakLine, at: start, effectiveRange: nil) != nil
        else { return false }
        return !parser.isThematicBreakLine(source.substring(with: NSRange(location: start, length: end - start)))
    }
}
