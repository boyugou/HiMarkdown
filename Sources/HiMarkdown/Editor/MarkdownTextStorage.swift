import AppKit

/// Keeps attribute fixing local to each edit and lets a full restyle install
/// its attribute runs in one operation without reporting a character edit.
final class MarkdownTextStorage: NSTextStorage {
    private var backing = NSMutableAttributedString(string: "")

    override var string: String { backing.string }
    override var length: Int { backing.length }

    override func attributes(at location: Int, effectiveRange range: NSRangePointer?) -> [NSAttributedString.Key: Any] {
        backing.attributes(at: location, effectiveRange: range)
    }

    // Native attribute fixing probes individual keys across many runs. Forward
    // those queries directly so each probe does not bridge every key and value
    // through the Swift dictionary returned by the primitive above.
    override func attribute(_ attrName: NSAttributedString.Key, at location: Int, effectiveRange range: NSRangePointer?) -> Any? {
        backing.attribute(attrName, at: location, effectiveRange: range)
    }

    override func attribute(_ attrName: NSAttributedString.Key, at location: Int, longestEffectiveRange range: NSRangePointer?, in rangeLimit: NSRange) -> Any? {
        backing.attribute(attrName, at: location, longestEffectiveRange: range, in: rangeLimit)
    }

    override func attributes(at location: Int, longestEffectiveRange range: NSRangePointer?, in rangeLimit: NSRange) -> [NSAttributedString.Key: Any] {
        backing.attributes(at: location, longestEffectiveRange: range, in: rangeLimit)
    }

    override func replaceCharacters(in range: NSRange, with str: String) {
        backing.replaceCharacters(in: range, with: str)
        edited(.editedCharacters, range: range, changeInLength: (str as NSString).length - range.length)
    }

    override func replaceCharacters(in range: NSRange, with attrString: NSAttributedString) {
        let replacementLength = attrString.length
        if range.location == 0, range.length == length {
            backing = NSMutableAttributedString(attributedString: attrString)
        } else {
            backing.replaceCharacters(in: range, with: attrString)
        }
        edited([.editedCharacters, .editedAttributes], range: range, changeInLength: replacementLength - range.length)
    }

    override func setAttributes(_ attrs: [NSAttributedString.Key: Any]?, range: NSRange) {
        backing.setAttributes(attrs, range: range)
        edited(.editedAttributes, range: range, changeInLength: 0)
    }

    func setRenderedContent(_ rendered: NSAttributedString, limitingAttributeInvalidation: Bool = false) {
        // Keep TextKit's selection adjustment inside an explicit transaction,
        // even though installing the backing buffer is a single operation.
        beginEditing()
        defer { endEditing() }
        let oldLength = length
        // File contents compare literally, including canonically equivalent
        // Unicode sequences that must remain distinct in the source buffer.
        let sourceMatches = oldLength == rendered.length
            && string.utf16.elementsEqual(rendered.string.utf16)
        var changedRange = NSRange(location: 0, length: oldLength)
        if sourceMatches, limitingAttributeInvalidation {
            guard let range = changedAttributesRange(comparedTo: rendered) else { return }
            changedRange = range
        }
        backing = NSMutableAttributedString(attributedString: rendered)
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
