import Foundation

extension MarkdownParser {
    func parseAlertBlocks(from blocks: [MarkdownBlock], source: String) -> [MarkdownBlock] {
        let nsSource = source as NSString
        var alertBlocks: [MarkdownBlock] = []
        var index = 0

        while index < blocks.count {
            let block = blocks[index]
            guard block.kind == .quote, block.quotedCodeRanges.isEmpty,
                  let alertKind = alertKind(forLine: nsSource.substring(with: block.sourceRange)) else {
                index += 1
                continue
            }

            let markerBlock = block
            var lastQuoteBlock = block
            var nextIndex = index + 1
            // Code, math and tables are not in `blocks`. One of them between two quotes ends the alert.
            func isNextLine(_ block: MarkdownBlock) -> Bool {
                NSMaxRange(lastQuoteBlock.sourceRange) + lineBreakLength(after: lastQuoteBlock.sourceRange, in: source)
                    == block.sourceRange.location
            }
            while nextIndex < blocks.count, blocks[nextIndex].kind == .quote, isNextLine(blocks[nextIndex]) {
                lastQuoteBlock = blocks[nextIndex]
                nextIndex += 1
            }

            let sourceEnd = NSMaxRange(lastQuoteBlock.sourceRange)
            let contentStart: Int
            let contentLength: Int
            if lastQuoteBlock.sourceRange.location == markerBlock.sourceRange.location {
                contentStart = sourceEnd
                contentLength = 0
            } else {
                let markerEnd = NSMaxRange(markerBlock.sourceRange)
                let breakLength = lineBreakLength(after: markerBlock.sourceRange, in: source)
                contentStart = markerEnd + breakLength
                contentLength = max(0, sourceEnd - contentStart)
            }

            let content = NSRange(location: contentStart, length: contentLength)
            alertBlocks.append(
                MarkdownBlock(
                    kind: .alert(kind: alertKind),
                    sourceRange: NSRange(
                        location: markerBlock.sourceRange.location,
                        length: sourceEnd - markerBlock.sourceRange.location
                    ),
                    markupRange: markerBlock.sourceRange,
                    contentRange: content,
                    quotedCodeRanges: quotedCodeRanges(inAlertBody: content, source: nsSource)
                )
            )
            index = nextIndex
        }

        return alertBlocks
    }

    private func alertKind(forLine line: String) -> MarkdownBlock.AlertKind? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix(">") else { return nil }
        let afterMarker = trimmed.dropFirst().drop(while: { $0 == " " || $0 == "\t" })
        guard afterMarker.hasPrefix("[!"), let closing = afterMarker.firstIndex(of: "]") else { return nil }
        let typeStart = afterMarker.index(afterMarker.startIndex, offsetBy: 2)
        guard typeStart <= closing else { return nil }
        let typeText = afterMarker[typeStart..<closing].trimmingCharacters(in: .whitespaces).lowercased()
        let remainder = afterMarker[afterMarker.index(after: closing)...].trimmingCharacters(in: .whitespaces)
        guard remainder.isEmpty else { return nil }
        return MarkdownBlock.AlertKind(rawValue: typeText)
    }
}
