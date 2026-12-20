import Foundation
import MarkdownCore
import PlatformKit

/// Manual CSS tokenizer. Recognizes `/* */` comments, single/double-quoted
/// strings, numeric literals (with optional units folded into the number),
/// `@at-rules` as keywords, and identifiers that immediately precede a `:`
/// (property names in declaration position) as attributes.
public enum CSSSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["css", "scss", "less"]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.slash, scanner.peek(1) == SyntaxScannerASCII.star,
               let range = SyntaxScannerHelpers.scanBlockComment(&scanner, open: "/*", close: "*/") {
                tokens.append(SyntaxToken(range: range, kind: .comment))
                continue
            }
            if u == SyntaxScannerASCII.quote,
               let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.quote) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if u == SyntaxScannerASCII.apostrophe,
               let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.apostrophe) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if u == SyntaxScannerASCII.at, let next = scanner.peek(1),
               SyntaxScannerASCII.isIdentStart(next) {
                let start = scanner.index
                scanner.advance()
                _ = SyntaxScannerHelpers.scanIdentifier(&scanner)
                tokens.append(SyntaxToken(
                    range: NSRange(location: start, length: scanner.index - start),
                    kind: .keyword
                ))
                continue
            }
            if SyntaxScannerASCII
                .isDigit(u) ||
                (u == SyntaxScannerASCII.dot && scanner.peek(1).map(SyntaxScannerASCII.isDigit) == true) {
                let start = scanner.index
                if u == SyntaxScannerASCII.dot { scanner.advance() }
                _ = SyntaxScannerHelpers.scanNumber(&scanner)
                while let c = scanner.peek(), SyntaxScannerASCII.isLetter(c) || c == 0x25 { // '%'
                    scanner.advance()
                }
                tokens.append(SyntaxToken(
                    range: NSRange(location: start, length: scanner.index - start),
                    kind: .number
                ))
                continue
            }
            if SyntaxScannerASCII.isIdentStart(u) || u == SyntaxScannerASCII.dash,
               let range = SyntaxScannerHelpers.scanCSSIdent(&scanner) {
                var cursor = scanner.index
                while cursor < scanner.units.count {
                    let c = scanner.units[cursor]
                    if c == SyntaxScannerASCII.space || c == SyntaxScannerASCII.tab {
                        cursor += 1
                    } else {
                        break
                    }
                }
                if cursor < scanner.units.count, scanner.units[cursor] == SyntaxScannerASCII.colon {
                    tokens.append(SyntaxToken(range: range, kind: .attribute))
                }
                continue
            }

            scanner.advance()
        }

        return tokens
    }
}

private extension SyntaxScannerHelpers {
    /// Scans a CSS identifier, which permits a leading `-` and embedded `-`.
    static func scanCSSIdent(_ scanner: inout SyntaxScanner) -> NSRange? {
        guard let first = scanner.peek() else { return nil }
        let start = scanner.index
        if first == SyntaxScannerASCII.dash {
            scanner.advance()
        }
        guard let next = scanner.peek(), SyntaxScannerASCII.isIdentStart(next) else {
            scanner.index = start
            return nil
        }
        scanner.advance()
        while let c = scanner.peek(), SyntaxScannerASCII.isIdentContinue(c) || c == SyntaxScannerASCII.dash {
            scanner.advance()
        }
        return NSRange(location: start, length: scanner.index - start)
    }
}
