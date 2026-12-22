import Foundation

/// Delimiters on different lines are necessary for an inline construct to span
/// a soft break. The ordinary scanner still decides whether a pair is valid.
struct SoftBreakMarkers: OptionSet {
    let rawValue: UInt8
    static let link = Self(rawValue: 1 << 0)
    static let code = Self(rawValue: 1 << 1)
    static let math = Self(rawValue: 1 << 2)
    static let star = Self(rawValue: 1 << 3)
    static let underscore = Self(rawValue: 1 << 4)
    static let tilde = Self(rawValue: 1 << 5)
    static let htmlTag = Self(rawValue: 1 << 6)
    static let emphasis: Self = [.star, .underscore, .tilde]

    fileprivate static func inLine(_ line: String) -> Self {
        var markers: Self = []
        for byte in line.utf8 {
            switch byte {
            case 0x5B, 0x29: markers.insert(.link) // [ or )
            case 0x60: markers.insert(.code)
            case 0x24: markers.insert(.math)
            case 0x2A: markers.insert(.star)
            case 0x5F: markers.insert(.underscore)
            case 0x7E: markers.insert(.tilde)
            case 0x3C: markers.insert(.htmlTag)
            default: break
            }
        }
        return markers
    }
}

extension MarkdownParser {
    /// Paragraphs and quotes can each wrap across consecutive lines of their own
    /// kind. Fenced code in a quote ends its paragraph. Container blocks can be appended out of order by the block parser.
    func softBreakSpans(
        in source: String,
        blocks: [MarkdownBlock],
        markers: SoftBreakMarkers,
        scan: (String, SoftBreakMarkers) -> [MarkdownSpan]
    ) -> [MarkdownSpan] {
        guard blocks.count > 1 else { return [] }
        let ordered = blocks.sorted { $0.sourceRange.location < $1.sourceRange.location }
        let raw = source as NSString
        var result: [MarkdownSpan] = []
        var start = 0
        while start < ordered.count {
            let kind = ordered[start].kind
            var end = start + 1
            if kind == .paragraph || kind == .quote, ordered[start].quotedCodeRanges.isEmpty {
                while end < ordered.count, ordered[end].kind == kind, ordered[end].quotedCodeRanges.isEmpty { end += 1 }
                if end > start + 1 {
                    let run = SoftBreakRun(ordered[start..<end], source: raw)
                    let possible = run.crossLineMarkers.intersection(markers)
                    if !possible.isEmpty {
                        result.append(contentsOf: scan(run.text, possible).compactMap(run.spanAcrossBreak))
                    }
                }
            }
            start = end
        }
        return result
    }
}

/// One offset per line maps both edges of a logical space to the original
/// break and quote prefix. Offsets, including empty image labels, are UTF-16.
private struct SoftBreakRun {
    struct Line {
        let joinedStart: Int
        let rawStart: Int
    }

    var text = ""
    var crossLineMarkers: SoftBreakMarkers = []
    private var lines: [Line] = []

    init(_ blocks: ArraySlice<MarkdownBlock>, source: NSString) {
        var length = 0
        var seen: SoftBreakMarkers = []
        for block in blocks where block.contentRange.location != NSNotFound {
            let range = block.contentRange
            let line = source.substring(with: range)
            if !lines.isEmpty {
                text.append(" ")
                length += 1
            }
            lines.append(Line(joinedStart: length, rawStart: range.location))
            length += range.length
            text.append(line)
            let here = SoftBreakMarkers.inLine(line)
            crossLineMarkers.formUnion(seen.intersection(here))
            seen.formUnion(here)
        }
    }

    private func line(at offset: Int) -> Line {
        var low = 0, high = lines.count
        while high - low > 1 {
            let mid = low + (high - low) / 2
            if lines[mid].joinedStart <= offset { low = mid } else { high = mid }
        }
        return lines[low]
    }

    private func rawOffset(_ offset: Int) -> Int {
        let line = line(at: offset)
        return line.rawStart + (offset - line.joinedStart)
    }

    private func rawRange(_ range: NSRange) -> NSRange {
        let start = rawOffset(range.location)
        return NSRange(location: start, length: rawOffset(NSMaxRange(range)) - start)
    }

    func spanAcrossBreak(_ span: MarkdownSpan) -> MarkdownSpan? {
        let range = span.sourceRange
        guard range.length > 0, line(at: NSMaxRange(range) - 1).joinedStart > range.location else { return nil }
        return MarkdownSpan(
            kind: span.kind,
            sourceRange: rawRange(range),
            openingMarkupRange: rawRange(span.openingMarkupRange),
            contentRange: rawRange(span.contentRange),
            closingMarkupRange: rawRange(span.closingMarkupRange),
            linkDestinationRange: span.linkDestinationRange.map(rawRange)
        )
    }
}
