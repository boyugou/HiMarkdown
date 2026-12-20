import AppKit
import MarkdownCore

extension MarkdownTextViewContainer {
    func applySetextHeadingReturnEdit(in selection: NSRange) -> Bool {
        guard !sourceCodeMode, singleSelectedRange() == selection,
              let heading = setextHeading(containingTitleAt: selection.location),
              let underline = heading.setextUnderlineRange else { return false }
        let text = sourceTextStorage.string as NSString
        let precedingLine = text.lineRange(for: NSRange(location: underline.location - 1, length: 0))
        let titleEnd = NSMaxRange(MarkdownBlockEditor.lineContentRange(in: text, lineRange: precedingLine))
        guard NSMaxRange(selection) <= titleEnd else { return false }
        let edit = selection.length == 0 && selection.location >= NSMaxRange(heading.contentRange)
            ? paragraphBreakAfterSetextHeading(heading)
            : splitSetextHeading(heading, selection: selection, titleEnd: titleEnd, in: text)
        guard let edit else { return false }

        applyStructuredReplacements(
            [(range: edit.replacementRange, replacement: edit.replacementString)],
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit,
            revealsSelectionAfterEdit: true
        )
        applyMarkdownRendering(preservingSelection: true)
        return true
    }

    private func splitSetextHeading(
        _ heading: MarkdownBlock, selection: NSRange, titleEnd: Int, in source: NSString
    ) -> MarkdownBlockEdit? {
        let start = heading.sourceRange.location
        let end = NSMaxRange(heading.sourceRange)
        let left = NSRange(location: start, length: selection.location - start)
        let right = NSRange(location: NSMaxRange(selection), length: titleEnd - NSMaxRange(selection))
        let visible = CharacterSet.whitespacesAndNewlines.inverted
        if source.rangeOfCharacter(from: visible, range: left).location == NSNotFound {
            // A break before all remaining title text keeps that title intact.
            if source.rangeOfCharacter(from: visible, range: right).location != NSNotFound {
                return inlineParagraphBreak(in: selection)
                    ?? MarkdownBlockEditor.paragraphBreakReturnEdit(text: source as String, selectedRange: selection)
            }
            // Replacing the entire title also removes its now meaningless rule.
            return MarkdownBlockEdit(
                replacementRange: heading.sourceRange,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: start, length: 0)
            )
        }
        guard let continuation = paragraphBreakAfterSetextHeading(heading) else { return nil }
        let authoredRule = source.substring(with: NSRange(location: titleEnd, length: end - titleEnd))
        let breakLength = continuation.selectedRangeAfterEdit.location - end
        let bodyBreak = (continuation.replacementString as NSString).substring(to: breakLength)
        let separator = authoredRule + bodyBreak
        let split = inlineParagraphBreak(in: selection, paragraphSeparator: separator)
        let plain = MarkdownBlockEditor.paragraphBreakReturnEdit(text: source as String, selectedRange: selection)
        guard let cut = split?.replacementRange ?? plain?.replacementRange,
              NSMaxRange(cut) <= titleEnd else { return nil }
        let pendingBody = source.substring(with: NSRange(location: NSMaxRange(cut), length: titleEnd - NSMaxRange(cut)))
        // Retain a separator after the new paragraph when another block had
        // immediately followed the original underline.
        let trailingBreak = (continuation.replacementString as NSString).substring(from: breakLength)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: cut.location, length: end - cut.location),
            replacementString: (split?.replacementString ?? separator) + pendingBody + trailingBreak,
            selectedRangeAfterEdit: split?.selectedRangeAfterEdit ?? NSRange(
                location: cut.location + separator.utf16.count,
                length: 0
            )
        )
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
        return MarkdownBlockEdit(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString + separator,
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit
        )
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
        guard let heading = setextHeading(containingTitleAt: location),
              location >= NSMaxRange(heading.contentRange) else { return nil }
        return heading
    }

    private func setextHeading(containingTitleAt location: Int) -> MarkdownBlock? {
        guard location >= 0, location < sourceTextStorage.length else { return nil }
        let point = NSRange(location: location, length: 0)
        if lastRenderedTextVersion == textVersion,
           let blocks = lastRenderedReparseBlocks, let index = lastRenderedBlockIndex {
            return index.candidateIndices(touching: point).lazy.map { blocks[$0] }.first { block in
                guard let underline = block.setextUnderlineRange else { return false }
                return block.sourceRange.location <= location && location < underline.location
            }
        }
        let source = sourceTextStorage.string as NSString
        let nextLine = NSMaxRange(source.lineRange(for: point))
        guard nextLine < source.length else { return nil }
        return setextHeading(withUnderlineAt: nextLine, in: source)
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
