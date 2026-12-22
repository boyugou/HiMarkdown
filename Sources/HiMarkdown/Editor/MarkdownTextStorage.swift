import AppKit

/// Keeps attribute fixing local to each edit and lets a full restyle install
/// its attribute runs in one operation without reporting a character edit.
final class MarkdownTextStorage: NSTextStorage {
    private var backing = NSMutableAttributedString(string: "")

    // The layout manager asks for the string many times in one pass, and each
    // conversion copies the whole document. Cleared before every edit is
    // announced, because the announcement reads the string.
    private var bridgedString: String?

    /// Set while a render of the whole document is installed.
    private var installsWholeDocument = false

    // Built on first use in source mode. An empty buffer and a trailing
    // newline each have a real, glyphless line.
    private var lineStarts: [Int] = []

    var sourceLineStarts: [Int] {
        if !lineStarts.isEmpty { return lineStarts }
        let starts = [0] + lineBreakEnds(from: 0, through: length)
        lineStarts = starts
        return starts
    }

    private func lineBreakEnds(from start: Int, through limit: Int) -> [Int] {
        var result: [Int] = []
        let source = backing.mutableString
        var position = start
        while position < limit {
            var end = 0, contentsEnd = 0
            source.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: position, length: 0))
            if end > contentsEnd { result.append(end) }
            position = end
        }
        return result
    }

    static func sourceLineIndex(at offset: Int, in starts: [Int]) -> Int {
        var low = 0, high = starts.count
        while low < high {
            let mid = low + (high - low) / 2
            if starts[mid] <= offset { low = mid + 1 } else { high = mid }
        }
        return max(0, low - 1)
    }

    private func updateSourceLines(after range: NSRange, delta: Int) {
        guard !lineStarts.isEmpty else { return }
        // Include a neighbor on each side: the edit can join or split CRLF.
        let first = Self.sourceLineIndex(at: max(0, range.location - 1), in: lineStarts)
        let suffix = Self.sourceLineIndex(at: NSMaxRange(range) + 1, in: lineStarts) + 1
        let hasSuffix = suffix < lineStarts.count
        let end = hasSuffix ? lineStarts[suffix] + delta : length
        var newBreaks = lineBreakEnds(from: lineStarts[first], through: end)
        if hasSuffix {
            newBreaks.removeLast() // The preserved suffix already begins here.
            if delta != 0 {
                for index in suffix..<lineStarts.count { lineStarts[index] += delta }
            }
        }
        lineStarts.replaceSubrange((first + 1)..<suffix, with: newBreaks)
    }

    override var string: String {
        if let bridgedString { return bridgedString }
        let string = backing.string
        bridgedString = string
        return string
    }

    override var length: Int { backing.length }

    func character(at location: Int) -> unichar {
        backing.mutableString.character(at: location)
    }

    func lineStart(containing location: Int) -> Int {
        var start = 0
        backing.mutableString.getLineStart(
            &start,
            end: nil,
            contentsEnd: nil,
            for: NSRange(location: location, length: 0)
        )
        return start
    }

    func isSourceLineBreak(at location: Int) -> Bool {
        // The caller already has a UTF-16 line start from Foundation. Check
        // one code unit without rebuilding or scanning the source string.
        switch character(at: location) {
        case 0x0A, 0x0D, 0x85, 0x2028, 0x2029: true
        default: false
        }
    }

    override func attributes(at location: Int, effectiveRange range: NSRangePointer?) -> [NSAttributedString.Key: Any] {
        backing.attributes(at: location, effectiveRange: range)
    }

    // Native attribute fixing probes individual keys across many runs. Forward
    // those queries directly so each probe does not bridge every key and value
    // through the Swift dictionary returned by the primitive above.
    override func attribute(
        _ attrName: NSAttributedString.Key,
        at location: Int,
        effectiveRange range: NSRangePointer?
    ) -> Any? {
        backing.attribute(attrName, at: location, effectiveRange: range)
    }

    override func attribute(
        _ attrName: NSAttributedString.Key,
        at location: Int,
        longestEffectiveRange range: NSRangePointer?,
        in rangeLimit: NSRange
    ) -> Any? {
        backing.attribute(attrName, at: location, longestEffectiveRange: range, in: rangeLimit)
    }

    override func attributes(
        at location: Int,
        longestEffectiveRange range: NSRangePointer?,
        in rangeLimit: NSRange
    ) -> [NSAttributedString.Key: Any] {
        backing.attributes(at: location, longestEffectiveRange: range, in: rangeLimit)
    }

    override func replaceCharacters(in range: NSRange, with str: String) {
        backing.replaceCharacters(in: range, with: str)
        bridgedString = nil
        let delta = (str as NSString).length - range.length
        updateSourceLines(after: range, delta: delta)
        edited(.editedCharacters, range: range, changeInLength: delta)
    }

    override func replaceCharacters(in range: NSRange, with attrString: NSAttributedString) {
        let replacementLength = attrString.length
        if range.location == 0, range.length == length {
            backing = NSMutableAttributedString(attributedString: attrString)
        } else {
            backing.replaceCharacters(in: range, with: attrString)
        }
        bridgedString = nil
        let delta = replacementLength - range.length
        updateSourceLines(after: range, delta: delta)
        edited([.editedCharacters, .editedAttributes], range: range, changeInLength: delta)
    }

    override func setAttributes(_ attrs: [NSAttributedString.Key: Any]?, range: NSRange) {
        backing.setAttributes(attrs, range: range)
        edited(.editedAttributes, range: range, changeInLength: 0)
    }

    /// Whether an edit is being fixed and laid out. The layout manager moves the
    /// caret during that time. Attributes changed then are neither fixed nor laid
    /// out: text can lose the font that has its glyphs.
    private(set) var isProcessingEdit = false

    override func processEditing() {
        isProcessingEdit = true
        defer { isProcessingEdit = false }
        super.processEditing()
    }

    /// The default reads and writes the attributes through this class, which
    /// converts every dictionary. While the whole document is installed, all of
    /// it is reported as edited, so the buffer can be fixed directly. Fonts go
    /// through the default, which gives text the styled font lacks, such as Chinese
    /// or an emoji, a font that has it. The layout manager does not do that itself:
    /// without this step the text has no glyphs and disappears.
    override func fixAttributes(in range: NSRange) {
        if installsWholeDocument {
            backing.fixParagraphStyleAttribute(in: range)
            backing.fixAttachmentAttribute(in: range)
            super.fixFontAttribute(in: range)
        } else {
            super.fixAttributes(in: range)
        }
    }

    func setRenderedContent(_ rendered: NSAttributedString, limitingAttributeInvalidation: Bool = false) {
        // Keep TextKit's selection adjustment inside an explicit transaction,
        // even though installing the backing buffer is a single operation.
        beginEditing()
        defer {
            endEditing()
            installsWholeDocument = false
        }
        let oldLength = length
        // File contents compare literally, including canonically equivalent
        // Unicode sequences that must remain distinct in the source buffer.
        let sourceMatches = oldLength == rendered.length
            && string.utf16.elementsEqual(rendered.string.utf16)
        if !sourceMatches { lineStarts.removeAll() }
        var changedRange = NSRange(location: 0, length: oldLength)
        if sourceMatches, limitingAttributeInvalidation {
            guard let range = changedAttributesRange(comparedTo: rendered) else { return }
            changedRange = range
        }
        backing = NSMutableAttributedString(attributedString: rendered)
        if !sourceMatches { bridgedString = nil }
        installsWholeDocument = changedRange.length == oldLength
        let mask: NSTextStorageEditActions = sourceMatches
            ? .editedAttributes
            : [.editedCharacters, .editedAttributes]
        edited(mask, range: changedRange, changeInLength: rendered.length - oldLength)
    }

    /// A source-mode render can retint earlier lines (for example, when a fence
    /// closes). Compare actual runs so unchanged layout above the edit stays
    /// valid without guessing how far Markdown syntax can reach.
    private func changedAttributesRange(comparedTo rendered: NSAttributedString) -> NSRange? {
        var index = 0
        var firstChange: Int?
        var endOfChanges = 0
        while index < rendered.length {
            var oldRange = CFRange()
            var newRange = CFRange()
            let old = CFAttributedStringGetAttributes(backing, index, &oldRange)
            let new = CFAttributedStringGetAttributes(rendered, index, &newRange)
            let end = min(oldRange.location + oldRange.length, newRange.location + newRange.length)
            if !CFEqual(old, new) {
                if firstChange == nil { firstChange = index }
                endOfChanges = end
            }
            index = end
        }
        return firstChange.map { NSRange(location: $0, length: endOfChanges - $0) }
    }
}
