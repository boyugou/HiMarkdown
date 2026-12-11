import AppKit

extension MarkdownTextView {
    func shouldReplaceCharacters(inRanges ranges: [NSValue], with strings: [String]) -> Bool {
        // A native single Replace can target an insertion point. After a
        // document switch the user must select a range or find a match first.
        guard ranges.allSatisfy({ $0.rangeValue.length > 0 }) else { return false }
        return shouldChangeText(inRanges: ranges, replacementStrings: strings)
    }
}
