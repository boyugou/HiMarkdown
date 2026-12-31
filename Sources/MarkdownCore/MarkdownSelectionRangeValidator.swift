import Foundation

public enum MarkdownSelectionRangeValidator {
    /// TextKit can offer either half of a Windows line ending as a
    /// selection endpoint. Treat the pair as one step, like a joined emoji.
    public static func characterBoundary(near offset: Int, forward: Bool, in source: NSString) -> Int {
        guard offset > 0, offset < source.length else { return min(max(0, offset), source.length) }
        if source.character(at: offset) == 10, source.character(at: offset - 1) == 13 {
            return forward ? offset + 1 : offset - 1
        }
        let character = source.rangeOfComposedCharacterSequence(at: offset)
        guard character.location < offset else { return offset }
        return forward ? NSMaxRange(character) : character.location
    }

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
