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
                    informativeText: L(
                        "A match covers only part of a character. Search for the full character and try again."
                    ),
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
            return authorizeFindReplacements(ranges, with: strings)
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
        return authorizeFindReplacements(ranges, with: strings)
    }

    override func performTextFinderAction(_ sender: Any?) {
        // The menu command can run while the Find bar is closed. Its action
        // dispatch is the earliest point where AppKit still has the caret.
        guard let item = sender as? NSMenuItem, let container = markdownContainer,
              item.tag == NSTextFinder.Action.replaceAll.rawValue
              || item.tag == NSTextFinder.Action.replaceAllInSelection.rawValue else {
            super.performTextFinderAction(sender)
            return
        }
        findCaretBeforeSelectionReset = (
            selectedRange().location,
            container.textVersion,
            container.installedDocumentSessionID
        )
        defer { findCaretBeforeSelectionReset = nil }
        super.performTextFinderAction(sender)
    }

    func rememberFindCaretBeforeChangingSelection(to ranges: [NSValue]) {
        guard let container = markdownContainer,
              !container.isApplyingRendering, !container.isApplyingExternalUpdate, !container.isApplyingStructuredEdit,
              enclosingScrollView?.isFindBarVisible == true else { return }
        let emptySelection = NSRange(location: 0, length: 0)
        guard ranges.count == 1, ranges[0].rangeValue == emptySelection else { return }
        let previous = selectedRange()
        guard previous != emptySelection else { return }

        // The Find bar's All button asks NSTextFinder to clear the selection
        // just before authorizing the bulk replacement.
        findCaretBeforeSelectionReset = (previous.location, container.textVersion, container.installedDocumentSessionID)
        DispatchQueue.main.async { [weak self] in
            self?.findCaretBeforeSelectionReset = nil
        }
    }

    private func authorizeFindReplacements(_ ranges: [NSValue], with strings: [String]) -> Bool {
        let container = markdownContainer
        let selection = selectedRange()
        let savedCaret = findCaretBeforeSelectionReset
        findCaretBeforeSelectionReset = nil
        let caret: Int
        // The visual editor can normalize AppKit's temporary selection
        // into the first visible glyph before this callback.
        if let savedCaret, let container,
           savedCaret.version == container.textVersion, savedCaret.sessionID == container.installedDocumentSessionID {
            caret = savedCaret.location
        } else {
            caret = selection.location
        }
        guard shouldChangeText(inRanges: ranges, replacementStrings: strings) else { return false }
        guard ranges.count > 1, ranges.count == strings.count, let container else { return true }

        // AppKit restores a single selection covering every match during
        // undo. Tie a safe writing position to the native text undo group
        // so typing directly after Undo or Redo cannot replace that span.
        var displacement = 0
        for (value, replacement) in zip(ranges, strings) {
            let match = value.rangeValue
            if match.location < caret {
                displacement += replacement.utf16.count - min(match.length, caret - match.location)
            }
        }
        container.registerStructuredSelectionUndo(
            from: [NSValue(range: NSRange(location: caret, length: 0))],
            to: [NSValue(range: NSRange(location: caret + displacement, length: 0))],
            revealsSelection: true
        )
        return true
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
