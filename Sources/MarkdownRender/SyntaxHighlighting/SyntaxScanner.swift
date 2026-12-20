import Foundation
import MarkdownCore
import PlatformKit

/// Shared UTF-16 cursor used by the per-language highlighters.
///
/// Tokenizers operate over `[unichar]` rather than `String.UnicodeScalarView`
/// so emitted `NSRange` values line up exactly with the `NSAttributedString`
/// the renderer applies them to — no UTF-8/UTF-16 index translation needed.
public struct SyntaxScanner {
    public let units: [unichar]
    public var index: Int = 0

    public init(_ source: String) {
        var buffer = [unichar](repeating: 0, count: (source as NSString).length)
        (source as NSString).getCharacters(&buffer, range: NSRange(location: 0, length: buffer.count))
        self.units = buffer
    }

    public var isAtEnd: Bool { index >= units.count }

    public func peek(_ offset: Int = 0) -> unichar? {
        let i = index + offset
        return i < units.count ? units[i] : nil
    }

    /// True when the remaining input starts with the given ASCII string.
    public func matches(_ ascii: String) -> Bool {
        let bytes = Array(ascii.utf16)
        guard index + bytes.count <= units.count else { return false }
        for k in 0..<bytes.count where units[index + k] != bytes[k] {
            return false
        }
        return true
    }

    mutating func advance(_ count: Int = 1) {
        index = min(units.count, index + count)
    }
}

public enum SyntaxScannerASCII {
    public static let space: unichar = 0x20
    public static let tab: unichar = 0x09
    public static let newline: unichar = 0x0A
    public static let cr: unichar = 0x0D
    public static let backslash: unichar = 0x5C
    public static let quote: unichar = 0x22
    public static let apostrophe: unichar = 0x27
    public static let backtick: unichar = 0x60
    public static let slash: unichar = 0x2F
    public static let star: unichar = 0x2A
    public static let hash: unichar = 0x23
    public static let lt: unichar = 0x3C
    public static let gt: unichar = 0x3E
    public static let amp: unichar = 0x26
    public static let dot: unichar = 0x2E
    public static let underscore: unichar = 0x5F
    public static let dash: unichar = 0x2D
    public static let zero: unichar = 0x30
    public static let nine: unichar = 0x39
    public static let upperA: unichar = 0x41
    public static let upperZ: unichar = 0x5A
    public static let lowerA: unichar = 0x61
    public static let lowerZ: unichar = 0x7A
    public static let lowerB: unichar = 0x62
    public static let lowerX: unichar = 0x78
    public static let lowerO: unichar = 0x6F
    public static let lowerR: unichar = 0x72
    public static let dollar: unichar = 0x24
    public static let at: unichar = 0x40
    public static let bang: unichar = 0x21
    public static let colon: unichar = 0x3A
    public static let semicolon: unichar = 0x3B

    public static func isDigit(_ u: unichar) -> Bool { u >= zero && u <= nine }
    public static func isHexDigit(_ u: unichar) -> Bool {
        return isDigit(u)
            || (u >= upperA && u <= upperA + 5)
            || (u >= lowerA && u <= lowerA + 5)
    }

    public static func isLetter(_ u: unichar) -> Bool {
        return (u >= upperA && u <= upperZ) || (u >= lowerA && u <= lowerZ)
    }

    public static func isIdentStart(_ u: unichar) -> Bool {
        return isLetter(u) || u == underscore || u == dollar
    }

    public static func isIdentContinue(_ u: unichar) -> Bool {
        return isLetter(u) || isDigit(u) || u == underscore || u == dollar
    }

    public static func isLineBreak(_ u: unichar) -> Bool { u == newline || u == cr }
}

public enum SyntaxScannerHelpers {
    /// Scans a `"..."` or `'...'` style string literal starting at the quote
    /// character. Handles backslash escapes and bails at end-of-line for
    /// languages that don't allow multi-line plain strings.
    public static func scanQuotedString(
        _ scanner: inout SyntaxScanner,
        quote: unichar,
        allowsNewlines: Bool = false,
        honorsEscapes: Bool = true
    ) -> NSRange? {
        guard scanner.peek() == quote else { return nil }
        let start = scanner.index
        scanner.advance()
        while let u = scanner.peek() {
            if honorsEscapes, u == SyntaxScannerASCII.backslash {
                scanner.advance()
                if !scanner.isAtEnd { scanner.advance() }
                continue
            }
            if u == quote {
                scanner.advance()
                return NSRange(location: start, length: scanner.index - start)
            }
            if !allowsNewlines, SyntaxScannerASCII.isLineBreak(u) {
                return NSRange(location: start, length: scanner.index - start)
            }
            scanner.advance()
        }
        return NSRange(location: start, length: scanner.index - start)
    }

    /// Scans until the end of the current line, returning the range covered
    /// (including the leading marker the caller already passed `start` for).
    public static func scanToLineEnd(_ scanner: inout SyntaxScanner, start: Int) -> NSRange {
        while let u = scanner.peek(), !SyntaxScannerASCII.isLineBreak(u) {
            scanner.advance()
        }
        return NSRange(location: start, length: scanner.index - start)
    }

    /// Scans a block comment from a leading `open` to the first `close`
    /// sequence, or end of source. The cursor is assumed to be positioned at
    /// the first character of `open`.
    public static func scanBlockComment(
        _ scanner: inout SyntaxScanner,
        open: String,
        close: String
    ) -> NSRange? {
        guard scanner.matches(open) else { return nil }
        let start = scanner.index
        scanner.advance(open.utf16.count)
        while !scanner.isAtEnd {
            if scanner.matches(close) {
                scanner.advance(close.utf16.count)
                return NSRange(location: start, length: scanner.index - start)
            }
            scanner.advance()
        }
        return NSRange(location: start, length: scanner.index - start)
    }

    /// Scans an integer or decimal numeric literal, including `0x` / `0b` /
    /// `0o` prefixes and a single decimal point. Returns `nil` if the
    /// current character is not a digit.
    public static func scanNumber(_ scanner: inout SyntaxScanner) -> NSRange? {
        guard let first = scanner.peek(), SyntaxScannerASCII.isDigit(first) else { return nil }
        let start = scanner.index
        if first == SyntaxScannerASCII.zero, let next = scanner.peek(1) {
            if next == SyntaxScannerASCII.lowerX || next == 0x58 {
                scanner.advance(2)
                while let u = scanner.peek(), SyntaxScannerASCII.isHexDigit(u) || u == SyntaxScannerASCII.underscore {
                    scanner.advance()
                }
                return NSRange(location: start, length: scanner.index - start)
            }
            if next == SyntaxScannerASCII.lowerB || next == 0x42 {
                scanner.advance(2)
                while let u = scanner.peek(),
                      u == SyntaxScannerASCII.zero || u == (SyntaxScannerASCII.zero + 1) || u == SyntaxScannerASCII
                          .underscore {
                    scanner.advance()
                }
                return NSRange(location: start, length: scanner.index - start)
            }
            if next == SyntaxScannerASCII.lowerO || next == 0x4F {
                scanner.advance(2)
                while let u = scanner.peek(),
                      (u >= SyntaxScannerASCII.zero && u <= SyntaxScannerASCII.zero + 7) || u == SyntaxScannerASCII
                          .underscore {
                    scanner.advance()
                }
                return NSRange(location: start, length: scanner.index - start)
            }
        }
        while let u = scanner.peek(), SyntaxScannerASCII.isDigit(u) || u == SyntaxScannerASCII.underscore {
            scanner.advance()
        }
        if scanner.peek() == SyntaxScannerASCII.dot,
           let next = scanner.peek(1), SyntaxScannerASCII.isDigit(next) {
            scanner.advance()
            while let u = scanner.peek(), SyntaxScannerASCII.isDigit(u) || u == SyntaxScannerASCII.underscore {
                scanner.advance()
            }
        }
        return NSRange(location: start, length: scanner.index - start)
    }

    /// Scans an identifier `[A-Za-z_$][A-Za-z0-9_$]*`. Returns `nil` if the
    /// current character cannot start an identifier.
    public static func scanIdentifier(_ scanner: inout SyntaxScanner) -> NSRange? {
        guard let first = scanner.peek(), SyntaxScannerASCII.isIdentStart(first) else { return nil }
        let start = scanner.index
        scanner.advance()
        while let u = scanner.peek(), SyntaxScannerASCII.isIdentContinue(u) {
            scanner.advance()
        }
        return NSRange(location: start, length: scanner.index - start)
    }

    /// Extracts the substring identified by `range` from the scanner's units.
    public static func substring(_ scanner: SyntaxScanner, range: NSRange) -> String {
        let slice = scanner.units[range.location..<range.location + range.length]
        return String(utf16CodeUnits: Array(slice), count: range.length)
    }
}
