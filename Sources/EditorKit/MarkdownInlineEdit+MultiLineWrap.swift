import Foundation
import MarkdownCore

public extension MarkdownInlineEditor {
    /// Per-line wrap for a selection spanning multiple lines. A single wrap
    /// around the whole selection (`**- a\n- b**`) breaks the first line's
    /// block marker and the span cannot render across the block boundary, so
    /// each line's selected CONTENT wraps instead: block-marker prefixes stay
    /// outside the delimiters and blank lines are skipped. When every
    /// non-blank segment is already wrapped, all of them unwrap.
    ///
    /// Returns nil for single-line selections (the caller's standard wrap
    /// handles those) and for selections with no wrappable content.
    static func multiLineWrapReplacements(
        text: String,
        selectedRange: NSRange,
        style: MarkdownInlineStyle
    ) -> (replacements: [(range: NSRange, replacement: String)], selectedRangeAfterEdit: NSRange)? {
        let source = text as NSString
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, in: source),
              selectedRange.length > 0,
              source.substring(with: selectedRange).contains(where: \.isNewline) else {
            return nil
        }

        var segments: [NSRange] = []
        var location = selectedRange.location
        let selectionEnd = NSMaxRange(selectedRange)
        while location < selectionEnd {
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            defer { location = NSMaxRange(lineRange) }
            let line = source.substring(with: lineRange)
            let markerLength = blockMarkerPrefixLength(of: line)
            var start = max(selectedRange.location, lineRange.location + markerLength)
            var end = min(selectionEnd, NSMaxRange(lineRange))
            // Trim line endings and surrounding spaces so delimiters hug the
            // content (whitespace-adjacent delimiters render literally).
            while end > start, isTrimmable(source.character(at: end - 1)) { end -= 1 }
            while start < end, isTrimmable(source.character(at: start)) { start += 1 }
            guard end > start else { continue }
            segments.append(NSRange(location: start, length: end - start))
        }
        guard !segments.isEmpty else { return nil }

        let delimiter = style.delimiter
        let shouldUnwrap = segments.allSatisfy { segment in
            let segmentText = source.substring(with: segment)
            return style.removalDelimiters.contains { wrap in
                segmentText.hasPrefix(wrap) && segmentText.hasSuffix(wrap)
                    && (segmentText as NSString).length >= 2 * (wrap as NSString).length
            }
        }

        var replacements: [(range: NSRange, replacement: String)] = []
        var delta = 0
        for segment in segments {
            let segmentText = source.substring(with: segment)
            let replacement: String
            if shouldUnwrap {
                let wrap = style.removalDelimiters.first {
                    segmentText.hasPrefix($0) && segmentText.hasSuffix($0)
                } ?? delimiter
                let wrapLength = (wrap as NSString).length
                let ns = segmentText as NSString
                replacement = ns.substring(with: NSRange(location: wrapLength, length: ns.length - 2 * wrapLength))
            } else {
                replacement = delimiter + segmentText + delimiter
            }
            replacements.append((segment, replacement))
            delta += (replacement as NSString).length - segment.length
        }

        let first = replacements[0].range.location
        let lastEnd = NSMaxRange(replacements[replacements.count - 1].range) + delta
        return (replacements, NSRange(location: first, length: max(0, lastEnd - first)))
    }

    private static func blockMarkerPrefixLength(of line: String) -> Int {
        if let task = MarkdownBlockMarkerParser.taskListRemovalPrefixLength(in: line) { return task }
        if let unordered = MarkdownBlockMarkerParser.unorderedListRemovalPrefixLength(in: line) { return unordered }
        if let ordered = MarkdownBlockMarkerParser.orderedListRemovalPrefixLength(in: line) { return ordered }
        if let quote = MarkdownBlockMarkerParser.blockquoteRemovalPrefixLength(in: line) { return quote }
        if let heading = MarkdownBlockMarkerParser.headingMarker(in: line) { return heading.range.length }
        return 0
    }

    private static func isTrimmable(_ character: unichar) -> Bool {
        character == 0x20 || character == 0x09 || character == 0x0A || character == 0x0D
    }
}
