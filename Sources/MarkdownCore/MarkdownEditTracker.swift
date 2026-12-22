import Foundation

/// Tracks which part of a document has been edited since it was last parsed or rendered, in the
/// coordinates of the text as it is now, so the next parse and render can be limited to it.
///
/// An edit is recorded in two steps. `recordEdit` takes the edit's range in the coordinates of the
/// text BEFORE the edit (what the platform's change callback reports) and plans the paragraphs
/// around it to reparse. `remap` then carries the stored window through every later character
/// mutation: multi-range structured edits record every window up front and apply replacements one
/// by one, and keystrokes in different paragraphs accumulate windows across edits, so any edit
/// below a recorded window shifts the text it described.
public final class MarkdownEditTracker {
    /// The union of the reparse windows of every edit since the last `consume()`, or nil.
    public var pendingRange: NSRange?
    /// The window the last render consumed.
    public var lastConsumedRange: NSRange?
    /// Set for an edit an incremental window cannot represent: the next parse covers the whole text.
    public var forcesFullReparse = false

    /// Every character mutation since the last `consume()` composed into one edit relative to the
    /// text that was last parsed: `range` in the parse's coordinates was replaced by text whose
    /// length is `range.length + delta`. The reparse planner reads a block model in one coordinate
    /// space and an edit in the same space, so with several edits between two parses the planner
    /// must see this composite edit, never the latest edit alone.
    private var composite: (range: NSRange, delta: Int)?

    /// The unchanged prefix ends here in both the parsed and current source.
    public var firstUnparsedEditLocation: Int? { composite?.range.location }

    public init() {}

    /// What the last parse describes, for planning the window of an edit.
    public struct ParsedState {
        /// The last parse's blocks in source order; nil when there is none, so no window can be planned.
        public var sourceOrderedBlocks: [MarkdownBlock]?
        /// The UTF-16 length of the text those blocks were parsed from.
        public var sourceLength: Int?
        /// Ranges of spans that cross a soft line break (multi-line emphasis, link, or inline math).
        /// An edit inside one changes text on lines that its own line does not show.
        public var multiLineSpanRanges: [NSRange]
        /// Index over the same source-ordered blocks, in the last parse's coordinates.
        public var sourceOrderedBlockIndex: MarkdownSourceRangeIndex?

        public init(
            sourceOrderedBlocks: [MarkdownBlock]?, sourceLength: Int?, multiLineSpanRanges: [NSRange],
            sourceOrderedBlockIndex: MarkdownSourceRangeIndex? = nil
        ) {
            self.sourceOrderedBlocks = sourceOrderedBlocks
            self.sourceLength = sourceLength
            self.multiLineSpanRanges = multiLineSpanRanges
            self.sourceOrderedBlockIndex = sourceOrderedBlockIndex
        }
    }

    /// Records an edit whose range, in the coordinates of the text before the edit, was
    /// `affectedRange`. `source` is the text as it is now. `editApplied` says whether the edit has
    /// already changed `source` (a change callback records after the change) or is about to (a
    /// structured edit records, then applies); in the first case `remap` has already composed it.
    /// `reachesOtherLines` marks an edit that the lines it touches do not describe: one that inserts
    /// several lines, or removes a delimiter that text on another line may have paired with.
    public func recordEdit(
        affectedRange: NSRange, source: String, parsed: ParsedState, sourceCodeMode: Bool,
        editApplied: Bool = true, reachesOtherLines: Bool = false
    ) {
        let sourceLength = (source as NSString).length
        let fullDocumentRange = NSRange(location: 0, length: sourceLength)
        func markWholeDocument() {
            pendingRange = pendingRange.map { NSUnionRange($0, fullDocumentRange) } ?? fullDocumentRange
        }
        // A deletion at the end reports a range past the end of the text it leaves. The composite
        // edit has that change already.
        guard MarkdownSelectionRangeValidator.isValid(affectedRange, sourceLength: sourceLength)
            || (editApplied && composite != nil) else {
            return markWholeDocument()
        }

        let blocks: [MarkdownBlock]
        if sourceCodeMode {
            blocks = []
        } else if let sourceOrderedBlocks = parsed.sourceOrderedBlocks {
            blocks = sourceOrderedBlocks
        } else {
            // No block list (the first edit after open, or after a snapshot invalidation):
            // planning a narrow window would need a synchronous whole-document parse on the
            // keystroke path, a multi-second stall on a large document. Mark everything pending and
            // let the debounced render perform the one parse it would do anyway.
            return markWholeDocument()
        }
        // The block model is from the last parse, so the planner needs the edit in the parse's
        // coordinates and the net length change since the parse: it maps a boundary-sensitive
        // block's range into the new text with that delta, the same delta `parseIncremental`
        // applies against the last parsed document. With earlier edits since the parse that is the
        // composite of all of them, not this edit alone.
        let editRange: NSRange
        let editDelta: Int
        if blocks.isEmpty {
            // Nothing to map: the edit is planned in the text's own coordinates (source code mode).
            editRange = affectedRange
            editDelta = 0
        } else if let composite {
            editDelta = composite.delta
            editRange = editApplied
                ? composite.range
                : NSUnionRange(composite.range, Self.parseRange(of: affectedRange, through: composite))
        } else {
            editRange = affectedRange
            editDelta = sourceLength - (parsed.sourceLength ?? sourceLength)
        }
        // Inside a span that crosses a soft line break the slice needs the span's other lines as
        // well. `affectedRange` is the replaced range before the edit, the coordinates the captured
        // span ranges are in.
        if reachesOtherLines
            || Self.editIntersects(affectedRange, multiLineSpanRanges: parsed.multiLineSpanRanges) {
            guard !blocks.isEmpty, let window = MarkdownReparseWindowPlanner().selfContainedWindow(
                source: source as NSString,
                sortedBlocks: blocks,
                editRange: editRange,
                editDelta: editDelta,
                blockIndex: parsed.sourceOrderedBlockIndex
            ) else {
                if reachesOtherLines { forcesFullReparse = true }
                return markWholeDocument()
            }
            pendingRange = pendingRange.map { NSUnionRange($0, window) } ?? window
            return
        }
        let planned = MarkdownReparseWindowPlanner().reparseRange(
            source: source,
            parsedBlocks: blocks,
            editRange: editRange,
            editDelta: editDelta,
            parsedBlocksAreSourceOrdered: true,
            sourceOrderedBlockIndex: sourceCodeMode ? nil : parsed.sourceOrderedBlockIndex
        )
        let window = Self.paragraphExpanded(planned, in: source as NSString)
        pendingRange = pendingRange.map { NSUnionRange($0, window) } ?? window
    }

    /// Forces the next parse to cover the whole text, for a change that no edit describes.
    public func recordFullReparse() {
        forcesFullReparse = true
    }

    /// Carries the stored window through a character mutation. `editedRange` is the edit's range in
    /// POST-edit coordinates, as `NSTextStorageDelegate.didProcessEditing` reports it.
    public func remap(forEditedRange editedRange: NSRange, delta: Int) {
        // Compose this edit into the composite one. Its range before the edit is the edited range
        // with the replaced length (the inserted length minus the net change).
        let replaced = NSRange(location: editedRange.location, length: max(0, editedRange.length - delta))
        if let composite {
            let parseRange = Self.parseRange(of: replaced, through: composite)
            self.composite = (NSUnionRange(composite.range, parseRange), composite.delta + delta)
        } else {
            composite = (replaced, delta)
        }
        guard let pending = pendingRange else { return }
        let pendingUpperBound = pending.location + pending.length
        let preEditUpperBound = editedRange.location + max(0, editedRange.length - delta)

        if pendingUpperBound <= editedRange.location {
            return
        }
        let location: Int
        let upperBound: Int
        if pending.location >= preEditUpperBound {
            location = pending.location + delta
            upperBound = pendingUpperBound + delta
        } else {
            // The window overlaps the edited region: keep its start, extend over the edit's
            // post-edit extent, and shift the tail.
            location = min(pending.location, editedRange.location)
            upperBound = max(pendingUpperBound + delta, editedRange.location + editedRange.length)
        }
        let clampedLocation = max(0, location)
        pendingRange = NSRange(location: clampedLocation, length: max(0, upperBound - clampedLocation))
    }

    /// `range` (in the text before an edit) expressed in the text after it. `editedRange` is the
    /// edit's range in post-edit coordinates; positions inside replaced text collapse to its start.
    public static func remapped(_ range: NSRange, throughEditOf editedRange: NSRange, delta: Int) -> NSRange {
        let preEditUpperBound = editedRange.location + max(0, editedRange.length - delta)
        func map(_ position: Int) -> Int {
            if position >= preEditUpperBound { return position + delta }
            return min(position, editedRange.location)
        }
        let lower = max(0, map(range.location))
        let upper = max(lower, map(NSMaxRange(range)))
        return NSRange(location: lower, length: upper - lower)
    }

    /// Marks the pending window handled: a render consumed it.
    public func consume() {
        lastConsumedRange = pendingRange
        pendingRange = nil
        forcesFullReparse = false
        composite = nil
    }

    public func clear() {
        pendingRange = nil
        lastConsumedRange = nil
        forcesFullReparse = false
        composite = nil
    }

    /// `range`, in the coordinates of the text as it is now, expressed in the coordinates of the
    /// text that was last parsed. The composite edit replaced `composite.range` there with text
    /// that now spans `composite.range.length + composite.delta`; positions before it are
    /// unchanged, positions after it are shifted back by the delta, and positions inside it
    /// collapse into the composite's own range.
    private static func parseRange(of range: NSRange, through composite: (range: NSRange, delta: Int)) -> NSRange {
        let compositeStart = composite.range.location
        let compositeEnd = NSMaxRange(composite.range)
        let currentEnd = compositeEnd + composite.delta
        func map(_ position: Int, inside: Int) -> Int {
            if position < compositeStart { return position }
            if position <= currentEnd { return inside }
            return position - composite.delta
        }
        let start = map(range.location, inside: compositeStart)
        let end = max(start, map(NSMaxRange(range), inside: compositeEnd))
        return NSRange(location: start, length: end - start)
    }

    /// Whether `affectedRange` (pre-edit coordinates) touches a span captured as crossing a soft
    /// line break. A zero-length insertion is inside a span when its location falls within the
    /// span's range or at its end; a non-empty replacement is checked for overlap.
    private static func editIntersects(_ affectedRange: NSRange, multiLineSpanRanges: [NSRange]) -> Bool {
        for range in multiLineSpanRanges {
            if affectedRange.length == 0 {
                if NSLocationInRange(affectedRange.location, range) || affectedRange.location == NSMaxRange(range) {
                    return true
                }
            } else if NSIntersectionRange(affectedRange, range).length > 0 {
                return true
            }
        }
        return false
    }

    private static func paragraphExpanded(_ range: NSRange, in source: NSString) -> NSRange {
        let fullRange = NSRange(location: 0, length: source.length)
        guard MarkdownSelectionRangeValidator.isValid(range, sourceLength: fullRange.length) else {
            return fullRange
        }
        return source.paragraphRange(for: range).clamped(to: fullRange)
    }
}
