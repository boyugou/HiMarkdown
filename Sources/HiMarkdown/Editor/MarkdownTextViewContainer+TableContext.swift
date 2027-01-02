import AppKit

extension MarkdownTextViewContainer {
    func updateTableContextAvailability(_ isAvailable: Bool) {
        guard tableContextAvailable != isAvailable else { return }
        tableContextAvailable = isAvailable
        tableContextAvailabilityChanged?(isAvailable)
    }

    func isTableContextAvailable(at characterLocation: Int) -> Bool {
        tableContextRange(at: characterLocation) != nil
    }

    func tableContextRange(at characterLocation: Int) -> NSRange? {
        guard characterLocation >= 0,
              characterLocation <= (textView.string as NSString).length else {
            return nil
        }

        if textView.hasCurrentRenderedSource, lastRenderedSnapshot?.sourceCodeMode == sourceCodeMode {
            if sourceCodeMode {
                return textView.tableBlock(containing: characterLocation, markedBy: .hiMarkdownSourceTable)
            }
            if let quoted = textView.tableBlock(containing: characterLocation, markedBy: .hiMarkdownLiteralTable) {
                return quoted
            }
        }

        if lastRenderedTextVersion == textVersion,
           lastRenderedDocument != nil || lastRenderedReparseBlocks != nil,
           let ranges = lastRenderedTableBlockRanges {
            // A quoted grid is drawn over quote blocks and has no table rows
            // in the parser's top-level table index.
            if textView.activeTableCellField?.editContext?.carrierLocation == characterLocation,
               let range = textView.frozenTableBlock(containing: characterLocation) {
                return range
            }
            return tableContextRange(in: ranges, characterLocation: characterLocation)
        }

        return MarkdownTableEditor.parseTableBlock(
            text: textView.string,
            cursorLocation: characterLocation,
            allowHeaderless: true
        )?.blockRange
    }

    private func tableContextRange(in ranges: [NSRange], characterLocation: Int) -> NSRange? {
        guard !ranges.isEmpty else { return nil }
        var low = ranges.startIndex
        var high = ranges.endIndex
        while low < high {
            let mid = low + (high - low) / 2
            if ranges[mid].location <= characterLocation {
                low = mid + 1
            } else {
                high = mid
            }
        }
        guard low > ranges.startIndex else { return nil }
        let range = ranges[low - 1]
        if NSLocationInRange(characterLocation, range) || characterLocation == NSMaxRange(range) {
            return range
        }
        return nil
    }
}
