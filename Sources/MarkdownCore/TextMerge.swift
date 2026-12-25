import Foundation

/// Brings together two texts that were made from one, such as what a person typed here
/// and what another device wrote into the file meanwhile. It works on whole lines and
/// compares bytes, so nothing that looks equal but is written differently gets lost.
public enum TextMerge {
    /// Nil when both changed the same lines, or lines right beside each other: then only
    /// the person can tell what the text should be.
    public static func merge(base: String, ours: String, theirs: String) -> String? {
        let base = lines(of: base)
        let ourChanges = changes(from: base, to: lines(of: ours))
        let theirChanges = changes(from: base, to: lines(of: theirs))
        var merged: [UInt8] = []
        var line = 0, our = 0, their = 0
        while our < ourChanges.count || their < theirChanges.count {
            let next: Change
            if our == ourChanges.count {
                next = theirChanges[their]
                their += 1
            } else if their == theirChanges.count {
                next = ourChanges[our]
                our += 1
            } else {
                let mine = ourChanges[our], other = theirChanges[their]
                if mine == other {
                    their += 1
                } else if mine.range.lowerBound <= other.range.upperBound,
                          other.range.lowerBound <= mine.range.upperBound {
                    return nil
                }
                let isMineFirst = mine.range.lowerBound <= other.range.lowerBound
                next = isMineFirst ? mine : other
                if isMineFirst { our += 1 } else { their += 1 }
            }
            for index in line..<next.range.lowerBound { merged += base[index] }
            for added in next.lines { merged += added }
            line = next.range.upperBound
        }
        for index in line..<base.count { merged += base[index] }
        return String(decoding: merged, as: UTF8.self)
    }

    /// The one place where `new` differs from `old`, in whole lines, or nil when they are
    /// the same. Replacing only that place keeps the caret and the rest of the page.
    public static func replacement(from old: String, to new: String) -> (range: NSRange, text: String)? {
        let old = lines(of: old), new = lines(of: new)
        let middle = differingPart(old, new)
        guard !middle.old.isEmpty || !middle.new.isEmpty else { return nil }
        func text(_ lines: ArraySlice<Line>) -> String { String(decoding: lines.joined(), as: UTF8.self) }
        return (
            NSRange(
                location: text(old[..<middle.old.lowerBound]).utf16.count, length: text(old[middle.old]).utf16.count
            ),
            text(new[middle.new])
        )
    }

    /// Everything that has to be replaced in `old` to get `new`, from the start to the end. Of a
    /// line that has changed, it is only the part from the first to the last difference.
    public static func replacements(from old: String, to new: String) -> [(range: NSRange, text: String)] {
        let lines = lines(of: old)
        var result: [(range: NSRange, text: String)] = []
        var line = 0, location = 0
        func add(_ old: ArraySlice<Line>, _ new: ArraySlice<Line>) {
            let before = Array(String(decoding: old.joined(), as: UTF8.self).unicodeScalars)
            let after = Array(String(decoding: new.joined(), as: UTF8.self).unicodeScalars)
            let part = differingPart(before, after)
            func length(_ scalars: ArraySlice<Unicode.Scalar>) -> Int {
                scalars.reduce(0) { $0 + UTF16.width($1) }
            }
            if !part.old.isEmpty || !part.new.isEmpty {
                var text = String.UnicodeScalarView()
                text.append(contentsOf: after[part.new])
                result.append((
                    NSRange(
                        location: location + length(before[..<part.old.lowerBound]), length: length(before[part.old])
                    ),
                    String(text)
                ))
            }
            location += length(before[...])
        }
        for change in changes(from: lines, to: Self.lines(of: new)) {
            for index in line..<change.range
                .lowerBound { location += String(decoding: lines[index], as: UTF8.self).utf16.count }
            if change.range.count == change.lines.count {
                for (old, new) in zip(change.range, change.lines) { add(lines[old...old], [new]) }
            } else {
                add(lines[change.range], change.lines)
            }
            line = change.range.upperBound
        }
        return result
    }

    /// Where a selection is after these replacements, which are in the order of the text. A caret
    /// is left of one that begins or ends in a replaced part.
    public static func selection(
        _ selection: NSRange,
        after replacements: [(range: NSRange, text: String)]
    ) -> NSRange {
        func moved(_ offset: Int) -> Int {
            var shift = 0
            for (range, text) in replacements {
                // Right before a change, a caret stays where it is.
                guard range.location < offset else { break }
                let length = text.utf16.count
                if offset < NSMaxRange(range) { return range.location + shift + min(offset - range.location, length) }
                shift += length - range.length
            }
            return offset + shift
        }
        let start = moved(selection.location), ends = [selection.location, NSMaxRange(selection)]
        let isWhole = !replacements.contains { range, _ in
            ends.contains { range.location < $0 && $0 < NSMaxRange(range) }
        }
        return NSRange(location: start, length: isWhole ? moved(NSMaxRange(selection)) - start : 0)
    }

    private typealias Line = ArraySlice<UInt8>

    /// Lines of the changed text that stand where `range` was in the original.
    private struct Change: Equatable {
        let range: Range<Int>
        let lines: ArraySlice<Line>
    }

    /// Every line with its line break, so that joining them gives the text again.
    private static func lines(of text: String) -> [Line] {
        let bytes = Array(text.utf8)
        var lines: [Line] = []
        var start = 0
        while start < bytes.count {
            let end = bytes[start...].firstIndex(of: 0x0A).map { $0 + 1 } ?? bytes.count
            lines.append(bytes[start..<end])
            start = end
        }
        return lines
    }

    private static func differingPart<Part: Equatable>(
        _ old: [Part], _ new: [Part]
    ) -> (old: Range<Int>, new: Range<Int>) {
        let limit = min(old.count, new.count)
        var start = 0
        while start < limit, old[start] == new[start] { start += 1 }
        var end = 0
        while end < limit - start, old[old.count - 1 - end] == new[new.count - 1 - end] { end += 1 }
        return (start..<(old.count - end), start..<(new.count - end))
    }

    private static func changes(from old: [Line], to new: [Line]) -> [Change] {
        let part = differingPart(old, new)
        guard !part.old.isEmpty || !part.new.isEmpty else { return [] }
        // Comparing two long texts that have little in common line by line takes too long.
        // They count as one change.
        guard part.old.count * part.new.count <= 4_000_000 else {
            return [Change(range: part.old, lines: new[part.new])]
        }
        var removed = Set<Int>(), added = Set<Int>()
        for change in new[part.new].difference(from: old[part.old]) {
            switch change {
            case let .remove(offset, _, _): removed.insert(part.old.lowerBound + offset)
            case let .insert(offset, _, _): added.insert(part.new.lowerBound + offset)
            }
        }
        var changes: [Change] = []
        var from = part.old.lowerBound, to = part.new.lowerBound
        while from < part.old.upperBound || to < part.new.upperBound {
            let start = (from, to)
            while removed.contains(from) || added.contains(to) {
                if removed.contains(from) { from += 1 } else { to += 1 }
            }
            if start != (from, to) { changes.append(Change(range: start.0..<from, lines: new[start.1..<to])) }
            from += 1
            to += 1
        }
        return joined(changes, in: old)
    }

    /// Brings changes together that only equal lines keep apart, such as a sentence that went away
    /// and the blank line that came for it. Which of several blank lines counts as the new one is
    /// the choice of the system's comparison, and versions of the system choose differently. A
    /// change that seems to touch the next paragraph would need a decision without a reason.
    private static func joined(_ changes: [Change], in old: [Line]) -> [Change] {
        changes.reduce(into: []) { result, next in
            guard let last = result.last else { return result.append(next) }
            let between = old[last.range.upperBound..<next.range.lowerBound]
            let count = between.count
            func startsWithGap(_ lines: ArraySlice<Line>) -> Bool {
                (lines + between).prefix(count).elementsEqual(between)
            }
            func endsWithGap(_ lines: ArraySlice<Line>) -> Bool {
                (between + lines).suffix(count).elementsEqual(between)
            }
            if startsWithGap(old[last.range]), startsWithGap(last.lines) {
                result[result.count - 1] = Change(
                    range: last.range.lowerBound + count..<next.range.upperBound,
                    lines: (last.lines + between).dropFirst(count) + next.lines
                )
            } else if endsWithGap(old[next.range]), endsWithGap(next.lines) {
                result[result.count - 1] = Change(
                    range: last.range.lowerBound..<next.range.upperBound - count,
                    lines: last.lines + (between + next.lines).dropLast(count)
                )
            } else {
                result.append(next)
            }
        }
    }
}
