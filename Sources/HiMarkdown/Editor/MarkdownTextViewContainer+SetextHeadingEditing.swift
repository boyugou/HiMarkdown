import AppKit
import EditorKit
import MarkdownCore

extension MarkdownTextViewContainer {
    func applySetextHeadingReturnEdit(in selection: NSRange) -> Bool {
        guard !sourceCodeMode, singleSelectedRange() == selection,
              let heading = setextHeading(containingTitleAt: selection.location),
              let edit = MarkdownSetextHeadingEdit.returnEdit(
                  in: sourceTextStorage.string, heading: heading, selection: selection,
                  inlineBreak: inlineParagraphBreak
              ) else { return false }

        applySetextEdit(edit)
        return true
    }

    func deleteSetextHeadingBoundary(forward: Bool) -> Bool {
        guard !sourceCodeMode, textView.selectedRanges.count == 1 else { return false }
        let selection = textView.selectedRange()
        let adjacent = forward ? selection.location : selection.location - 1
        guard selection.length == 0, (0..<sourceTextStorage.length).contains(adjacent),
              MarkdownSetextHeadingEdit.mayCrossBoundary(sourceTextStorage.character(at: adjacent))
        else { return false }
        let source = sourceTextStorage.string
        guard let action = MarkdownSetextHeadingEdit.deletingBoundary(
            at: selection.location, forward: forward, in: source,
            parse: parseBeforeEdit, syntaxOptions: syntaxOptions
        ) else { return false }
        switch action {
        case .join(let edit):
            applySetextEdit(edit)
        case .move(let destination):
            textView.setSelectedRange(NSRange(location: destination, length: 0))
            textView.scrollRangeToVisible(textView.selectedRange())
        }
        return true
    }

    // The replacement spans the underline. Both split and join must restore
    // the writing position on undo, without selecting the hidden source.
    private func applySetextEdit(_ edit: MarkdownBlockEdit) {
        applyStructuredReplacements(
            [(range: edit.replacementRange, replacement: edit.replacementString)],
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit,
            revealsSelectionAfterEdit: true
        )
        applyMarkdownRendering(preservingSelection: true)
    }

    private func setextHeading(containingTitleAt location: Int) -> MarkdownBlock? {
        guard location >= 0, location < sourceTextStorage.length else { return nil }
        let point = NSRange(location: location, length: 0)
        func containsTitle(_ block: MarkdownBlock) -> Bool {
            guard let underline = block.setextUnderlineRange else { return false }
            return block.sourceRange.location <= location && location < underline.location
        }

        if let blocks = lastRenderedReparseBlocks, let index = lastRenderedBlockIndex {
            let previous = index.candidateIndices(touching: point).lazy.map { blocks[$0] }.first(where: containsTitle)
            if lastRenderedTextVersion == textVersion { return previous }
            // The underline may be several source lines below the edited
            // character. Use the old heading only as a hint to check live text.
            if previous != nil { return parseBeforeEdit.document.blocks.first(where: containsTitle) }
        }

        let source = sourceTextStorage.string as NSString
        let nextLine = NSMaxRange(source.lineRange(for: point))
        guard nextLine < source.length else { return nil }
        let line = source.lineRange(for: NSRange(location: nextLine, length: 0))
        let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
        guard MarkdownParser().setextUnderlineLevel(in: source.substring(with: content)) != nil else { return nil }
        return parseBeforeEdit.document.blocks.first(where: containsTitle)
    }
}
