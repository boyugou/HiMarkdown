import Foundation
import MarkdownCore

public enum MarkdownSectionMove {
    case up
    case down
}

/// The source edit that swaps two sibling sections, with an optional editing
/// selection mapped through the same swap.
public struct MarkdownOutlineReorderEdit: Equatable {
    public let range: NSRange
    public let replacement: String
    public let movedHeadingLocation: Int
    public let originalHeadingRange: NSRange
    public let selectedRangeAfterEdit: NSRange?
}

public struct MarkdownOutlineMoveAvailability: Equatable, Sendable {
    public let canMoveUp: Bool
    public let canMoveDown: Bool

    public init(canMoveUp: Bool, canMoveDown: Bool) {
        self.canMoveUp = canMoveUp
        self.canMoveDown = canMoveDown
    }
}

/// Computes the source edit that moves an outline section up or down among its
/// siblings. A *section* is a heading plus everything beneath it until the next
/// heading of the same or shallower level — i.e. the heading and its whole
/// subtree. Moving swaps the section with the adjacent sibling section at the
/// same level; the entire subtree travels with the heading.
///
/// Returns `nil` when the move is not possible: the location is not a heading,
/// or there is no adjacent sibling in that direction (the section is first/last
/// under its parent, so moving would cross a parent boundary).
public enum MarkdownOutlineReorder {
    /// Computes per-heading move affordances in one pass over an already-built
    /// outline. This is intentionally separate from `edit`: SwiftUI rows ask
    /// for menu disabled state during every layout/update pass, and calling
    /// `edit` there reparses the document for every row.
    public static func moveAvailability(for items: [MarkdownOutlineItem])
        -> [MarkdownOutlineItem.ID: MarkdownOutlineMoveAvailability] {
        guard !items.isEmpty else { return [:] }

        var result: [MarkdownOutlineItem.ID: MarkdownOutlineMoveAvailability] = [:]
        result.reserveCapacity(items.count)
        for index in items.indices {
            result[items[index].id] = MarkdownOutlineMoveAvailability(
                canMoveUp: previousSibling(of: index, in: items) != nil,
                canMoveDown: nextSibling(of: index, in: items) != nil
            )
        }
        return result
    }

    public static func edit(
        in text: String,
        headingAt location: Int,
        move: MarkdownSectionMove,
        selection: NSRange? = nil,
        expectedHeading: MarkdownOutlineItem? = nil
    ) -> MarkdownOutlineReorderEdit? {
        let items = MarkdownOutline.items(for: text)
        guard let index = items.firstIndex(where: { $0.sourceRange.location == location }),
              expectedHeading.map({ $0 == items[index] }) ?? true else {
            return nil
        }

        switch move {
        case .down:
            guard let sibling = nextSibling(of: index, in: items) else { return nil }
            return swapEdit(
                first: index,
                second: sibling,
                movedIsFirst: false,
                in: text,
                items: items,
                selection: selection
            )
        case .up:
            guard let sibling = previousSibling(of: index, in: items) else { return nil }
            return swapEdit(
                first: sibling,
                second: index,
                movedIsFirst: true,
                in: text,
                items: items,
                selection: selection
            )
        }
    }

    /// The next heading at the same level with no shallower heading in between.
    private static func nextSibling(of index: Int, in items: [MarkdownOutlineItem]) -> Int? {
        let level = items[index].level
        var cursor = index + 1
        while cursor < items.count {
            if items[cursor].level < level { return nil }
            if items[cursor].level == level { return cursor }
            cursor += 1
        }
        return nil
    }

    private static func previousSibling(of index: Int, in items: [MarkdownOutlineItem]) -> Int? {
        let level = items[index].level
        var cursor = index - 1
        while cursor >= 0 {
            if items[cursor].level < level { return nil }
            if items[cursor].level == level { return cursor }
            cursor -= 1
        }
        return nil
    }

    /// Builds the swap of two adjacent sibling sections (`second` begins where
    /// `first`'s section ends). The replaced span covers both sections; the
    /// replacement is the second section's body, the first section's body, and
    /// the original trailing newlines, separated by a single blank line. This
    /// normalizes the junction so the moved section keeps one blank line from
    /// its new neighbor regardless of how each section was originally spaced.
    /// During a move-up the requested heading is the first one in the result.
    private static func swapEdit(
        first: Int,
        second: Int,
        movedIsFirst: Bool,
        in text: String,
        items: [MarkdownOutlineItem],
        selection: NSRange?
    ) -> MarkdownOutlineReorderEdit {
        let nsText = text as NSString
        let level = items[first].level
        let firstStart = items[first].sourceRange.location
        let secondStart = items[second].sourceRange.location
        let secondEnd = sectionEnd(after: second, level: level, items: items, length: nsText.length)

        let firstSection = nsText.substring(with: NSRange(location: firstStart, length: secondStart - firstStart))
        let secondSection = nsText.substring(with: NSRange(location: secondStart, length: secondEnd - secondStart))

        let firstBody = trimmingTrailingNewlines(firstSection)
        let secondBody = trimmingTrailingNewlines(secondSection)
        let trailing = String(secondSection.dropFirst(secondBody.count))
        // Match the document's line ending so a swap in a CRLF file doesn't
        // splice bare LF into the junction (mixed line endings).
        let newline = MarkdownLineEndingInference.lineEnding(
            in: nsText, startingAt: firstStart, before: secondEnd
        ) ?? "\n"
        let leading = secondBody + newline + newline
        let replacement = leading + firstBody + trailing

        let affectedRange = NSRange(location: firstStart, length: secondEnd - firstStart)
        let relocatedFirst = firstStart + leading.utf16.count
        let finalSelection = selection.flatMap { original in
            selectionAfterSwap(
                original, range: affectedRange, sourceLength: nsText.length,
                firstBody: NSRange(location: firstStart, length: firstBody.utf16.count),
                secondBody: NSRange(location: secondStart, length: secondBody.utf16.count),
                relocatedFirst: relocatedFirst, replacementLength: replacement.utf16.count
            )
        }
        return MarkdownOutlineReorderEdit(
            range: affectedRange,
            replacement: replacement,
            movedHeadingLocation: movedIsFirst ? firstStart : relocatedFirst,
            originalHeadingRange: items[movedIsFirst ? second : first].sourceRange,
            selectedRangeAfterEdit: finalSelection
        )
    }

    private static func selectionAfterSwap(
        _ selection: NSRange, range: NSRange, sourceLength: Int,
        firstBody: NSRange, secondBody: NSRange, relocatedFirst: Int, replacementLength: Int
    ) -> NSRange? {
        guard MarkdownSelectionRangeValidator.isValid(selection, sourceLength: sourceLength) else { return nil }
        let end = NSMaxRange(selection)
        let replacedEnd = NSMaxRange(range)
        let delta = replacementLength - range.length
        if selection.length > 0, selection.location <= range.location, end >= replacedEnd {
            return NSRange(location: selection.location, length: selection.length + delta)
        }
        if selection.location < range.location {
            return end <= range.location ? selection : NSRange(location: selection.location, length: 0)
        }
        // At end of file, a caret directly after the last body character
        // belongs to that body even when the file has no final newline.
        let followsFinalBody = selection.length == 0 && selection.location == sourceLength
            && NSMaxRange(secondBody) == sourceLength
        if selection.location >= replacedEnd, !followsFinalBody {
            return NSRange(location: selection.location + delta, length: selection.length)
        }

        let inFirst = selection.location < secondBody.location
        let body = inFirst ? firstBody : secondBody
        let newStart = inFirst ? relocatedFirst : range.location
        let newLocation = newStart + min(selection.location - body.location, body.length)
        let sectionEnd = inFirst ? secondBody.location : replacedEnd
        // A partial selection crossing a section boundary is disjoint after
        // the swap. Collapse at its mapped start so typing cannot overwrite
        // intervening text that the user never selected.
        guard end <= sectionEnd else { return NSRange(location: newLocation, length: 0) }
        let newEnd = newStart + min(end - body.location, body.length)
        return NSRange(location: newLocation, length: newEnd - newLocation)
    }

    private static func trimmingTrailingNewlines(_ text: String) -> String {
        var end = text.endIndex
        while end > text.startIndex {
            let prev = text.index(before: end)
            guard text[prev] == "\n" || text[prev] == "\r" else { break }
            end = prev
        }
        return String(text[text.startIndex..<end])
    }

    /// The source offset where the section beginning at `index` ends: the start
    /// of the next heading at level `<=` the section's, or end of text.
    private static func sectionEnd(
        after index: Int,
        level: Int,
        items: [MarkdownOutlineItem],
        length: Int
    ) -> Int {
        var cursor = index + 1
        while cursor < items.count {
            if items[cursor].level <= level { return items[cursor].sourceRange.location }
            cursor += 1
        }
        return length
    }
}
