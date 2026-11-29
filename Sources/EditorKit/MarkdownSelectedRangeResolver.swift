import Foundation
import MarkdownCore

public enum MarkdownSelectedRangeResolver {
    public static func singleRange(from ranges: [NSRange], sourceLength: Int) -> NSRange? {
        guard ranges.count == 1,
              let range = ranges.first,
              MarkdownSelectionRangeValidator.isValid(range, sourceLength: sourceLength) else {
            return nil
        }

        return range
    }

    public static func clampedRanges(from ranges: [NSRange], sourceLength: Int) -> [NSRange] {
        let clamped = ranges.compactMap { range -> NSRange? in
            guard range.location != NSNotFound,
                  range.length >= 0 else {
                return nil
            }

            let location = max(0, min(range.location, sourceLength))
            let maxLength = max(0, sourceLength - location)
            return NSRange(location: location, length: min(range.length, maxLength))
        }

        return clamped.isEmpty ? [NSRange(location: sourceLength, length: 0)] : clamped
    }

    public static func notificationLocation(from ranges: [NSRange], sourceLength: Int) -> Int {
        clampedRanges(from: ranges, sourceLength: sourceLength).first?.location ?? sourceLength
    }
}
