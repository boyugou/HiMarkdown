import Foundation

public enum MarkdownSelectionRangeValidator {
    public static func isValid(_ range: NSRange, in source: NSString) -> Bool {
        isValid(range, sourceLength: source.length)
    }

    public static func isValid(_ range: NSRange, sourceLength: Int) -> Bool {
        range.location != NSNotFound &&
            range.location >= 0 &&
            range.length >= 0 &&
            sourceLength >= 0 &&
            range.length <= sourceLength &&
            range.location <= sourceLength - range.length
    }
}
