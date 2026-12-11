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
        // AppKit can propose the ordinary text selection for single Replace,
        // even if Find did not select it. Validate against the current query
        // before the batch opens an undo group or touches the document.
        let scrollView = enclosingScrollView
        let field = scrollView?.findBarView.flatMap(findSearchField)
        let activeFieldEditor = field?.currentEditor() as? NSTextView
        let attributedQuery = activeFieldEditor?.attributedString() ?? field?.attributedStringValue
        if attributedQuery?.containsAttachments == true {
            // AppKit owns the matching rules for Insert Pattern tokens.
            return shouldChangeText(inRanges: ranges, replacementStrings: strings)
        }
        let pasteboard = NSPasteboard(name: .find)
        let changeCount = pasteboard.changeCount
        guard let query = pasteboard.string(forType: .string), !query.isEmpty else { return false }
        if scrollView?.isFindBarVisible == true, let field,
           !field.stringValue.isLiterallyEqual(to: query) {
            // A shared Find pasteboard may still hold another window's search.
            return false
        }
        typealias FindOption = NSPasteboard.PasteboardType.TextFinderOptionKey
        let metadata = pasteboard.propertyList(forType: .textFinderOptions) as? [String: Any]
        guard pasteboard.changeCount == changeCount else { return false }
        let caseInsensitive = metadata?[FindOption.textFinderCaseInsensitiveKey.rawValue] as? Bool ?? true
        let options: NSString.CompareOptions = caseInsensitive ? [.anchored, .caseInsensitive] : [.anchored]
        guard matches.allSatisfy({ source.range(of: query, options: options, range: $0) == $0 }) else {
            return false
        }

        let matchingType = (metadata?[FindOption.textFinderMatchingTypeKey.rawValue] as? Int)
            .flatMap(NSTextFinder.MatchingType.init(rawValue:)) ?? .contains
        if matchingType != .contains, !matchesWordBoundaries(matches, in: source, matchingType: matchingType) {
            return false
        }
        return shouldChangeText(inRanges: ranges, replacementStrings: strings)
    }

    private func matchesWordBoundaries(
        _ matches: [NSRange], in source: NSString, matchingType: NSTextFinder.MatchingType
    ) -> Bool {
        guard let tokenizer = CFStringTokenizerCreate(
            kCFAllocatorDefault, source as CFString, CFRange(location: 0, length: source.length),
            kCFStringTokenizerUnitWordBoundary, nil
        ) else { return false }

        return matches.allSatisfy { match in
            if matchingType == .startsWith || matchingType == .fullWord {
                CFStringTokenizerGoToTokenAtIndex(tokenizer, match.location)
                guard CFStringTokenizerGetCurrentTokenRange(tokenizer).location == match.location else { return false }
            }
            if matchingType == .endsWith || matchingType == .fullWord {
                let end = NSMaxRange(match)
                CFStringTokenizerGoToTokenAtIndex(tokenizer, end - 1)
                let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
                guard token.location != kCFNotFound, token.location + token.length == end else { return false }
            }
            return true
        }
    }

    private func findSearchField(in view: NSView) -> NSSearchField? {
        if let field = view as? NSSearchField { return field }
        for subview in view.subviews {
            if let field = findSearchField(in: subview) { return field }
        }
        return nil
    }
}
