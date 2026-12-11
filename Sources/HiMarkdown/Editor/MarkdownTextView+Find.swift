import AppKit
import MarkdownCore

extension MarkdownTextView {
    func shouldReplaceCharacters(inRanges ranges: [NSValue], with strings: [String]) -> Bool {
        guard let source = textStorage?.mutableString else { return false }
        let matches = ranges.map(\.rangeValue)
        guard matches.allSatisfy({ $0.length > 0 && MarkdownSelectionRangeValidator.isValid($0, in: source) }) else {
            return false
        }

        // AppKit authorizes a batch of replacements at once. A partial
        // character can look like a whole glyph in the find highlight.
        guard matches.allSatisfy({ source.rangeOfComposedCharacterSequences(for: $0) == $0 }) else {
            if let window, window.isVisible, window.attachedSheet == nil {
                AlertPresenter.presentMessage(
                    title: L("Replacement canceled"),
                    informativeText: L("A match covers only part of a character. Search for the full character and try again."),
                    on: window
                )
            }
            return false
        }
        return shouldChangeText(inRanges: ranges, replacementStrings: strings)
    }
}
