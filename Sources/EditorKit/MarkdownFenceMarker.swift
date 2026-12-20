import Foundation
import MarkdownCore

public struct MarkdownFenceMarker: Equatable {
    public let character: Character
    public let length: Int

    public var text: String {
        String(repeating: String(character), count: length)
    }

    public func closes(_ opening: MarkdownFenceMarker?) -> Bool {
        guard let opening else {
            return false
        }
        return character == opening.character && length >= opening.length
    }
}

public enum MarkdownFenceMarkerParser {
    /// Matches the block parser's fence acceptance exactly: at most three
    /// CHARACTERS of leading whitespace (space/tab/U+FEFF, counted like the
    /// parser's `leadingMarkdownIndentLength`), and a backtick fence's info
    /// string may not contain a backtick. The previous looser scan
    /// (unbounded indent, no info rule) made Return/typing treat
    /// 4-space-indented ``` lines as fences that the renderer showed as
    /// indented code.
    public static func marker(in line: String) -> MarkdownFenceMarker? {
        var indent = 0
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if character == " " || character == "\t" || character == "\u{FEFF}" { indent += 1 } else { break }
            if indent > 3 { return nil }
            index = line.index(after: index)
        }
        guard index < line.endIndex else { return nil }
        let first = line[index]
        guard first == "`" || first == "~" else { return nil }

        let marker = line[index...].prefix { $0 == first }
        guard marker.count >= 3 else { return nil }
        if first == "`" {
            let infoStart = line.index(index, offsetBy: marker.count)
            if line[infoStart...].contains("`") { return nil }
        }
        return MarkdownFenceMarker(character: first, length: marker.count)
    }
}

public extension MarkdownFenceMarkerParser {
    /// Character-level peek: whether the line's first non-space/non-tab
    /// character is one of `candidates` (UTF-16 code units). The open-fence
    /// and open-math prefix scans run per Return press over every line
    /// before the caret, and substring-ing each line allocated a String per
    /// line; this filter lets ordinary prose lines skip in a few character
    /// reads with no allocation. Must remain a SUPERSET of the line parsers'
    /// acceptance — they too skip only spaces and tabs before the marker.
    static func lineStartsWithCandidate(
        in source: NSString,
        lineRange: NSRange,
        candidates: (unichar) -> Bool
    ) -> Bool {
        var index = 0
        while index < lineRange.length {
            let char = source.character(at: lineRange.location + index)
            if char == 0x20 || char == 0x09 {
                index += 1
                continue
            }
            return candidates(char)
        }
        return false
    }
}
