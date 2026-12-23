import AppKit

extension MarkdownTextViewContainer {
    func updateCodeBlockContextAvailability(_ isAvailable: Bool) {
        guard codeBlockContextAvailable != isAvailable else { return }
        codeBlockContextAvailable = isAvailable
        codeBlockContextAvailabilityChanged?(isAvailable)
    }

    func updateCodeBlockContextAvailabilityForCurrentSelection() {
        guard let selectedRange = singleSelectedRange() else {
            updateCodeBlockContextAvailability(false)
            return
        }

        updateCodeBlockContextAvailability(isCodeBlockContextAvailable(at: selectedRange.location))
    }

    func isCodeBlockContextAvailable(at characterLocation: Int) -> Bool {
        let source = textView.string as NSString
        guard characterLocation >= 0,
              characterLocation <= source.length else {
            return false
        }

        // Menu/toolbar enablement, not an editing decision: the rendered fence
        // ranges answer in O(log n) and are at most one debounce-frame stale
        // between an edit and its render (the post-render selection pass
        // refreshes the answer). Requiring an exact text version here sent
        // EVERY keystroke through the full document-prefix fence scan below —
        // ~100 ms per keystroke at 10 MB. The scan remains only for a document
        // that has never rendered.
        if lastRenderedReparseBlocks != nil || lastRenderedDocument != nil {
            guard lastRenderedContainsFencedCodeBlock else { return false }
            return isCodeBlockContextAvailableInRenderedRanges(at: characterLocation)
        }
        return isCodeBlockContextAvailableByFenceScan(at: characterLocation, in: source)
    }

    private func isCodeBlockContextAvailableInRenderedRanges(at characterLocation: Int) -> Bool {
        guard let ranges = lastRenderedFencedCodeBlockRanges, !ranges.isEmpty else {
            return false
        }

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

        guard low > ranges.startIndex else { return false }
        let range = ranges[low - 1]
        return NSLocationInRange(characterLocation, range) || characterLocation == NSMaxRange(range)
    }

    private func isCodeBlockContextAvailableByFenceScan(at characterLocation: Int, in source: NSString) -> Bool {
        var scanner = MarkdownFenceScanner()
        var location = 0
        while true {
            let line = source.lineRange(for: NSRange(location: location, length: 0))
            let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)
            let kind = scanner.enter(content, in: source)
            if characterLocation < NSMaxRange(line) || NSMaxRange(line) >= source.length {
                return kind != .other
            }
            location = NSMaxRange(line)
        }
    }
}
