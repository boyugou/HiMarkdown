import AppKit
import MarkdownCore

extension MarkdownTextViewContainer {
    func applySetextHeadingReturnEdit(in selection: NSRange) -> Bool {
        guard !sourceCodeMode, selection.length == 0,
              let heading = setextHeadingEndingAtTitle(selection.location),
              singleSelectedRange() == selection,
              let edit = paragraphBreakAfterSetextHeading(heading) else { return false }

        apply(edit)
        applyMarkdownRendering(preservingSelection: true)
        return true
    }

    private func paragraphBreakAfterSetextHeading(_ heading: MarkdownBlock) -> MarkdownBlockEdit? {
        let end = NSMaxRange(heading.sourceRange)
        let text = sourceTextStorage.string
        guard let edit = MarkdownBlockEditor.paragraphBreakReturnEdit(
            text: text, selectedRange: NSRange(location: end, length: 0)
        ) else { return nil }

        let source = text as NSString
        let nextLine = NSMaxRange(source.lineRange(for: NSRange(location: end, length: 0)))
        guard nextLine < source.length else { return edit }
        let following = source.lineRange(for: NSRange(location: nextLine, length: 0))
        let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: following)
        guard !source.substring(with: content).trimmingCharacters(in: .whitespaces).isEmpty else { return edit }

        // Preserve a following block even when there was only one line break
        // after the underline. Otherwise new prose can join the next title.
        let separator = source.substring(with: NSRange(location: end, length: nextLine - end))
        return MarkdownBlockEdit(replacementRange: edit.replacementRange, replacementString: edit.replacementString + separator,
                                 selectedRangeAfterEdit: edit.selectedRangeAfterEdit)
    }

    /// Treat the hidden underline as part of the heading at either boundary.
    /// Deleted text should come from the visible title or the following prose.
    func moveAcrossSetextHeadingBoundary(forward: Bool) -> Bool {
        guard !sourceCodeMode, textView.selectedRanges.count == 1 else { return false }
        let selection = textView.selectedRange()
        guard selection.length == 0, (0...sourceTextStorage.length).contains(selection.location) else { return false }
        let destination: Int
        if forward {
            guard let heading = setextHeadingEndingAtTitle(selection.location),
                  let underline = heading.setextUnderlineRange else { return false }
            let source = sourceTextStorage.string as NSString
            let afterUnderline = NSMaxRange(source.lineRange(for: underline))
            // A heading at EOF without a terminator has no following line.
            guard afterUnderline > NSMaxRange(underline) else { return true }
            destination = afterUnderline
        } else {
            let position = selection.location
            guard position > 0, sourceTextStorage.isSourceLineBreak(at: position - 1),
                  let heading = setextHeadingImmediatelyBefore(position) else { return false }
            destination = NSMaxRange(heading.contentRange)
        }

        textView.setSelectedRange(NSRange(location: destination, length: 0))
        textView.scrollRangeToVisible(textView.selectedRange())
        return true
    }

    private func setextHeadingEndingAtTitle(_ location: Int) -> MarkdownBlock? {
        guard location >= 0, location < sourceTextStorage.length else { return nil }
        let character = sourceTextStorage.character(at: location)
        guard character == 0x20 || character == 0x09 || sourceTextStorage.isSourceLineBreak(at: location) else {
            return nil
        }
        let source = sourceTextStorage.string as NSString
        let nextLine = NSMaxRange(source.lineRange(for: NSRange(location: location, length: 0)))
        guard nextLine < source.length,
              let heading = setextHeading(withUnderlineAt: nextLine, in: source),
              location >= NSMaxRange(heading.contentRange) else { return nil }
        return heading
    }

    private func setextHeadingImmediatelyBefore(_ position: Int) -> MarkdownBlock? {
        let source = sourceTextStorage.string as NSString
        let preceding = source.lineRange(for: NSRange(location: position - 1, length: 0))
        let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: preceding)
        let line = source.substring(with: content)
        // A single separator is collapsed in visual mode. Additional blank
        // rows stay editable and keep their normal Backspace behavior.
        let isBlank = line.trimmingCharacters(in: .whitespaces).isEmpty
        if isBlank, lastRenderedTextVersion == textVersion,
           textView.paragraphSeparatorCaretLocation(forCharacterIndex: position - 1) != position { return nil }
        let underlineStart = isBlank && preceding.location > 0
            ? sourceTextStorage.lineStart(containing: preceding.location - 1)
            : preceding.location
        return setextHeading(withUnderlineAt: underlineStart, in: source)
    }

    private func setextHeading(withUnderlineAt location: Int, in source: NSString) -> MarkdownBlock? {
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
        // Ordinary Return and Backspace never have to parse merely to rule
        // out an adjacent underline. The compatible local shape is necessary.
        guard MarkdownParser().setextUnderlineLevel(in: source.substring(with: content)) != nil else { return nil }
        return currentParsedDocument(source: source as String).blocks.first {
            $0.setextUnderlineRange?.location == location
        }
    }
}
