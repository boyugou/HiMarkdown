import AppKit

extension MarkdownTextView {
    func selectedSourceForPasteboard(using plan: MarkdownSelectionReplacementPlan) -> String? {
        guard let container = markdownContainer, !container.sourceCodeMode else {
            return plan.selectedText(in: string as NSString)
        }
        let source = string as NSString
        let result = plan.sourceRanges.filter { $0.length > 0 }.map { range in
            if range.location == 0, range.length == source.length { return source as String }
            switch container.formattedSelection(in: range, copying: true)?.clipboardFragment() {
            case .markdown(let markdown): return markdown
            case .plainText: return plainCopyText(for: [range]) ?? ""
            case nil: return source.substring(with: range)
            }
        }.joined(separator: "\n")
        return result.isEmpty ? nil : result
    }

    func writeSelectedSourceToPasteboard(_ selectedSource: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(selectedSource, forType: .string)
    }

    func plainCopyText(for ranges: [NSRange]) -> String? {
        plainCopyContent(for: ranges)?.text
    }

    func plainCopyContent(for ranges: [NSRange]) -> (text: String, isTabular: Bool)? {
        let selected = ranges.filter { $0.length > 0 }
        guard !selected.isEmpty else { return nil }
        guard let container = markdownContainer,
              container.lastRenderedTextVersion == container.textVersion,
              container.lastRenderedSnapshot?.syntaxOptions == container.syntaxOptions,
              let document = container.lastRenderedDocument else {
            return MarkdownClipboardCommands.plainContent(
                from: string,
                ranges: selected,
                options: markdownContainer?.syntaxOptions ?? .default
            )
        }
        let projection = MarkdownClipboardProjection(
            document: document, options: container.syntaxOptions,
            orderedBlocks: container.lastRenderedReparseBlocks, blockIndex: container.lastRenderedBlockIndex,
            orderedSpans: container.lastRenderedSourceOrderedSpans, spanIndex: container.lastRenderedSpanIndex,
            nestedEmphasis: container.lastRenderedNestedEmphasisSpans,
            multiLineRanges: container.lastRenderedMultiLineSpanRanges
        )
        return projection.clipboardContent(in: selected)
    }

    func deleteSelectedSource(using plan: MarkdownSelectionReplacementPlan) {
        for range in plan.replacementRanges where range.length > 0 {
            guard shouldChangeText(in: range, replacementString: "") else {
                continue
            }

            textStorage?.replaceCharacters(in: range, with: "")
            didChangeText()
        }

        let selectionLocation = plan.replacementRanges.map(\.location).min() ?? 0
        setSelectedRange(NSRange(location: selectionLocation, length: 0))
    }

    func selectionReplacementPlan(replacementLength: Int) -> MarkdownSelectionReplacementPlan? {
        MarkdownSelectionReplacementPlan(
            ranges: selectedRanges.map(\.rangeValue),
            replacementLength: replacementLength,
            sourceLength: (string as NSString).length
        )
    }
}
