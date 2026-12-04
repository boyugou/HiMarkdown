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
        var openFence: CodeFenceMarker?
        var lineStart = 0

        while lineStart <= source.length {
            let lineRange = source.lineRange(for: NSRange(location: lineStart, length: 0))
            let contentRange = lineContentRange(for: lineRange, in: source)
            let caretOnSourceLine = characterLocation >= lineRange.location
                && characterLocation <= NSMaxRange(lineRange)
            let caretOnContentLine = characterLocation >= lineRange.location
                && characterLocation <= NSMaxRange(contentRange)

            if let fence = codeFenceMarker(in: contentRange, source: source) {
                if let open = openFence {
                    if fence.closes(open),
                       isCodeFenceClosingLine(fence, lineContentRange: contentRange, source: source) {
                        if caretOnContentLine {
                            return true
                        }
                        openFence = nil
                    } else if caretOnSourceLine {
                        return true
                    }
                } else {
                    openFence = fence
                    if caretOnSourceLine {
                        return true
                    }
                }
            } else if openFence != nil, caretOnSourceLine {
                return true
            }

            let nextLineStart = NSMaxRange(lineRange)
            if characterLocation < nextLineStart, openFence == nil {
                return false
            }
            if nextLineStart >= source.length { break }
            lineStart = nextLineStart
        }

        return false
    }

    private func lineContentRange(for lineRange: NSRange, in source: NSString) -> NSRange {
        var end = NSMaxRange(lineRange)
        while end > lineRange.location {
            let character = source.character(at: end - 1)
            if character == 0x0A || character == 0x0D {
                end -= 1
            } else {
                break
            }
        }
        return NSRange(location: lineRange.location, length: max(0, end - lineRange.location))
    }

    private func codeFenceMarker(in lineContentRange: NSRange, source: NSString) -> CodeFenceMarker? {
        let lineEnd = NSMaxRange(lineContentRange)
        var index = lineContentRange.location
        var indentationLength = 0
        while index < lineEnd {
            let character = source.character(at: index)
            if character == 0x20 || character == 0x09 || character == 0xFEFF {
                indentationLength += 1
                index += 1
            } else {
                break
            }
        }
        guard indentationLength <= 3, index < lineEnd else { return nil }

        let fenceCharacter = source.character(at: index)
        guard fenceCharacter == 0x60 || fenceCharacter == 0x7E else { return nil }

        let markerStart = index
        var markerLength = 0
        while index < lineEnd, source.character(at: index) == fenceCharacter {
            markerLength += 1
            index += 1
        }
        guard markerLength >= 3 else { return nil }

        if fenceCharacter == 0x60 {
            var suffixIndex = index
            while suffixIndex < lineEnd {
                if source.character(at: suffixIndex) == 0x60 {
                    return nil
                }
                suffixIndex += 1
            }
        }

        return CodeFenceMarker(
            character: fenceCharacter,
            length: markerLength,
            range: NSRange(location: markerStart, length: markerLength)
        )
    }

    private func isCodeFenceClosingLine(_ fence: CodeFenceMarker, lineContentRange: NSRange, source: NSString) -> Bool {
        var index = NSMaxRange(fence.range)
        let lineEnd = NSMaxRange(lineContentRange)
        while index < lineEnd {
            let character = source.character(at: index)
            guard character == 0x20 || character == 0x09 else {
                return false
            }
            index += 1
        }
        return true
    }
}

private struct CodeFenceMarker {
    let character: unichar
    let length: Int
    let range: NSRange

    func closes(_ opening: CodeFenceMarker) -> Bool {
        character == opening.character && length >= opening.length
    }
}
