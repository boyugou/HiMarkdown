import Foundation
import MarkdownCore

extension MarkdownRTFExporter {
    /// Marks each paragraph that starts with a right-to-left letter. `body` holds finished RTF.
    static func applyingWritingDirection(to body: String) -> String {
        let bytes = Array(body.utf8)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            let token = Token(at: index, in: bytes)
            output += bytes[index..<token.end]
            index = token.end
            guard token.word == "pard" else { continue }
            var end = index
            while end < bytes.count, case let property = Token(at: end, in: bytes), property.isParagraphProperty {
                end = property.end
            }
            guard direction(ofParagraphAt: end, in: bytes) == .rightToLeft else { continue }
            output += rightToLeftProperties(String(decoding: bytes[index..<end], as: UTF8.self)).utf8
            index = end
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// Alignment is physical in RTF. The indent has a second form that follows the direction.
    private static func rightToLeftProperties(_ properties: String) -> String {
        let mirrored = properties
            .replacingOccurrences(of: #"\\li([0-9]+)"#, with: #"\\li$1\\lin$1"#, options: .regularExpression)
            .replacingOccurrences(of: #"\brdrl"#, with: #"\brdrr"#)
        return #"\rtlpar"# + (properties.contains(#"\q"#) ? "" : #"\qr"#) + mirrored
    }

    /// The first letter decides. Code and link addresses do not count.
    private static func direction(ofParagraphAt start: Int, in bytes: [UInt8]) -> MarkdownWritingDirection? {
        var units: [unichar] = []
        var index = start
        while index < bytes.count {
            let token = Token(at: index, in: bytes)
            index = token.end
            switch token.word {
            case "par", "cell": return direction(of: units)
            case "f" where token.parameter == 1: return direction(of: units)
            case "u":
                units.append(unichar(truncatingIfNeeded: token.parameter ?? 0))
                index = min(index + 1, bytes.count) // the replacement for readers without Unicode
            case nil where bytes[token.start] == UInt8(ascii: "{"):
                let first = Token(at: index, in: bytes)
                guard first.isDestinationMark || first.word == "f" && first.parameter == 1 else { continue }
                index = endOfGroup(from: index, in: bytes)
            case nil where token.end == token.start + 1:
                units.append(unichar(bytes[token.start]))
            default: continue
            }
        }
        return direction(of: units)
    }

    private static func direction(of units: [unichar]) -> MarkdownWritingDirection? {
        let text = String(utf16CodeUnits: units, count: units.count) as NSString
        return MarkdownWritingDirection.ofFirstLetter(in: text, range: NSRange(location: 0, length: text.length))
    }

    private static func endOfGroup(from start: Int, in bytes: [UInt8]) -> Int {
        var depth = 1
        var index = start
        while index < bytes.count, depth > 0 {
            let token = Token(at: index, in: bytes)
            if token.end == token.start + 1 {
                if bytes[index] == UInt8(ascii: "{") { depth += 1 }
                if bytes[index] == UInt8(ascii: "}") { depth -= 1 }
            }
            index = token.end
        }
        return index
    }

    /// A control word with its number, a control symbol, or one plain character.
    private struct Token {
        let start: Int
        let end: Int
        var word: String?
        var parameter: Int?
        var isDestinationMark = false

        init(at start: Int, in bytes: [UInt8]) {
            self.start = start
            guard start + 1 < bytes.count, bytes[start] == UInt8(ascii: "\\") else {
                end = min(start + 1, bytes.count)
                return
            }
            var index = start + 1
            while index < bytes.count, Self.isLetter(bytes[index]) { index += 1 }
            guard index > start + 1 else {
                isDestinationMark = bytes[start + 1] == UInt8(ascii: "*")
                end = start + 2
                return
            }
            word = String(decoding: bytes[(start + 1)..<index], as: UTF8.self)
            let digits = index
            if index < bytes.count, bytes[index] == UInt8(ascii: "-") { index += 1 }
            while index < bytes.count, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[index]) { index += 1 }
            parameter = Int(String(decoding: bytes[digits..<index], as: UTF8.self))
            if index < bytes.count, bytes[index] == UInt8(ascii: " ") { index += 1 }
            end = index
        }

        var isParagraphProperty: Bool {
            guard let word else { return false }
            return ["li", "fi", "sa", "sb", "ql", "qr", "qc", "intbl", "box"].contains(word) || word.hasPrefix("brdr")
        }

        private static func isLetter(_ byte: UInt8) -> Bool {
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 0x20)
        }
    }
}
