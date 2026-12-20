import Foundation
import MarkdownCore
import PlatformKit

/// Manual Ruby tokenizer. Recognizes `#` line comments and `=begin`/`=end` block
/// comments, single/double/backtick strings, numeric literals, the reserved
/// word list, `:symbol` literals and `@ivar` / `@@cvar` / `$global` references
/// as attributes, and capitalized constants as types. Method names may end in
/// `?` or `!` (e.g. `empty?`, `save!`), which the identifier scan absorbs so
/// `defined?` matches as a keyword.
public enum RubySyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["ruby", "rb", "gemfile", "rake"]

    private static let keywords: Set<String> = [
        "__ENCODING__", "__LINE__", "__FILE__", "BEGIN", "END", "alias", "and",
        "begin", "break", "case", "class", "def", "defined?", "do", "else",
        "elsif", "end", "ensure", "false", "for", "if", "in", "module", "next",
        "nil", "not", "or", "redo", "rescue", "retry", "return", "self", "super",
        "then", "true", "undef", "unless", "until", "when", "while", "yield"
    ]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.hash {
                tokens.append(SyntaxToken(
                    range: SyntaxScannerHelpers.scanToLineEnd(&scanner, start: scanner.index),
                    kind: .comment
                ))
                continue
            }
            // `=begin` / `=end` block comments are only valid at column 0; the
            // approximate scan is good enough for a glance.
            if u == 0x3D, isAtLineStart(scanner), scanner.matches("=begin"),
               let range = SyntaxScannerHelpers.scanBlockComment(&scanner, open: "=begin", close: "=end") {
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
            if u == SyntaxScannerASCII.backtick,
               let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.backtick) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if SyntaxScannerASCII.isDigit(u), let range = SyntaxScannerHelpers.scanNumber(&scanner) {
                tokens.append(SyntaxToken(range: range, kind: .number))
                continue
            }
            // `::` scope operator — skip so the constant after it is not read as
            // a `:symbol`.
            if u == SyntaxScannerASCII.colon, scanner.peek(1) == SyntaxScannerASCII.colon {
                scanner.advance(2)
                continue
            }
            // `:symbol` literal.
            if u == SyntaxScannerASCII.colon, let next = scanner.peek(1), SyntaxScannerASCII.isIdentStart(next) {
                let start = scanner.index
                scanner.advance()
                _ = scanIdentifierWithSuffix(&scanner)
                tokens.append(SyntaxToken(
                    range: NSRange(location: start, length: scanner.index - start),
                    kind: .attribute
                ))
                continue
            }
            // `@ivar`, `@@cvar`, `$global`.
            if u == SyntaxScannerASCII.at || u == SyntaxScannerASCII.dollar {
                let start = scanner.index
                scanner.advance()
                if u == SyntaxScannerASCII.at, scanner.peek() == SyntaxScannerASCII.at { scanner.advance() }
                if let n = scanner.peek(), SyntaxScannerASCII.isIdentStart(n) {
                    _ = SyntaxScannerHelpers.scanIdentifier(&scanner)
                    tokens.append(SyntaxToken(
                        range: NSRange(location: start, length: scanner.index - start),
                        kind: .attribute
                    ))
                    continue
                }
                continue
            }
            if SyntaxScannerASCII.isIdentStart(u), let range = scanIdentifierWithSuffix(&scanner) {
                let word = SyntaxScannerHelpers.substring(scanner, range: range)
                if keywords.contains(word) {
                    tokens.append(SyntaxToken(range: range, kind: .keyword))
                } else if let first = word.unicodeScalars.first, first.properties.isUppercase {
                    tokens.append(SyntaxToken(range: range, kind: .type))
                }
                continue
            }

            scanner.advance()
        }

        return tokens
    }

    /// Scans an identifier, absorbing a single trailing `?` or `!` so Ruby
    /// predicate/bang method names (`empty?`, `save!`, `defined?`) are one token.
    private static func scanIdentifierWithSuffix(_ scanner: inout SyntaxScanner) -> NSRange? {
        guard let range = SyntaxScannerHelpers.scanIdentifier(&scanner) else { return nil }
        if let next = scanner.peek(), next == SyntaxScannerASCII.bang || next == 0x3F {
            scanner.advance()
            return NSRange(location: range.location, length: scanner.index - range.location)
        }
        return range
    }

    private static func isAtLineStart(_ scanner: SyntaxScanner) -> Bool {
        guard scanner.index > 0 else { return true }
        let previous = scanner.peek(-1)
        return previous == SyntaxScannerASCII.newline || previous == SyntaxScannerASCII.cr
    }
}
