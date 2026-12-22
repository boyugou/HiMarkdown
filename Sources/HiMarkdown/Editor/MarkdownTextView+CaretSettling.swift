import AppKit

extension MarkdownTextView {
    /// The nearest place at or beyond `location`, in the given direction, where AppKit
    /// lets a caret rest. It moves a caret out of the middle of a composed character,
    /// back to its start. Text after a marker or an empty line can begin with a mark that
    /// combines with the character before it: a vowel sign in Thai or Hindi, an accent,
    /// or the invisible selector left behind by an emoji.
    func caretBoundary(near location: Int, forward: Bool = true) -> Int {
        let source = string as NSString
        guard location > 0, location < source.length else { return min(max(0, location), source.length) }
        let character = source.rangeOfComposedCharacterSequence(at: location)
        guard character.location < location else { return location }
        return forward ? NSMaxRange(character) : character.location
    }

    /// Moves a caret out of text where it must not rest. Returns false when it is already
    /// where the rule wants it.
    ///
    /// The move posts a selection change, which applies every rule again. If two rules
    /// ever disagree, the caret stays where it is after a few moves. Without the limit
    /// they would call each other until the stack overflows.
    @discardableResult
    func settleCaret(at location: Int, forward: Bool = true) -> Bool {
        let target = caretBoundary(near: location, forward: forward)
        guard target != selectedRange().location, caretSettlingDepth < 8 else { return false }
        caretSettlingDepth += 1
        defer { caretSettlingDepth -= 1 }
        setSelectedRange(NSRange(location: target, length: 0))
        return true
    }
}
