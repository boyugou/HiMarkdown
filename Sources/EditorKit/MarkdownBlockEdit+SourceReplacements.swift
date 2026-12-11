import Foundation

extension MarkdownBlockEdit {
    struct SourceReplacement {
        let range: NSRange
        let text: String
    }

    /// Combines source-ordered, nonoverlapping edits while mapping both
    /// selection endpoints through the actual changes to the source.
    static func replacing(
        _ edits: [SourceReplacement], in source: NSString, preserving selection: NSRange
    ) -> Self? {
        guard let first = edits.first, let last = edits.last else { return nil }
        let range = NSUnionRange(first.range, last.range)
        var replacement = ""
        replacement.reserveCapacity(range.length)
        var position = range.location
        for edit in edits {
            let unchangedLength = edit.range.location - position
            if unchangedLength > 0 {
                replacement += source.substring(with: NSRange(location: position, length: unchangedLength))
            }
            replacement += edit.text
            position = NSMaxRange(edit.range)
        }

        func map(_ offset: Int) -> Int {
            var shift = 0
            for edit in edits {
                guard edit.range.location <= offset else { break }
                let newLength = edit.text.utf16.count
                if offset < NSMaxRange(edit.range) {
                    return edit.range.location + shift + min(offset - edit.range.location, newLength)
                }
                shift += newLength - edit.range.length
            }
            return offset + shift
        }

        let start = map(selection.location)
        let end = selection.length == 0 ? start : map(NSMaxRange(selection))
        return Self(
            replacementRange: range,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: start, length: end - start)
        )
    }
}
