import Foundation
import MarkdownCore
import PlatformKit

/// Manual Go tokenizer. Recognizes `//` and `/* */` comments, interpreted
/// (`"`) and raw (backtick) strings, rune literals (`'x'`), numeric literals, Go
/// keywords and predeclared identifiers, and capitalized identifiers as types.
public enum GoSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["go", "golang"]

    private static let keywords: Set<String> = [
        "break", "case", "chan", "const", "continue", "default", "defer",
        "else", "fallthrough", "for", "func", "go", "goto", "if", "import",
        "interface", "map", "package", "range", "return", "select", "struct",
        "switch", "type", "var",
        // Predeclared identifiers commonly read as keywords at a glance.
        "nil", "true", "false", "iota", "make", "new", "len", "cap", "append",
        "copy", "delete", "panic", "recover", "print", "println"
    ]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.slash, scanner.peek(1) == SyntaxScannerASCII.slash {
                let range = SyntaxScannerHelpers.scanToLineEnd(&scanner, start: scanner.index)
                tokens.append(SyntaxToken(range: range, kind: .comment))
                continue
            }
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
            if u == SyntaxScannerASCII.backtick,
               let range = SyntaxScannerHelpers.scanQuotedString(
                   &scanner,
                   quote: SyntaxScannerASCII.backtick,
                   allowsNewlines: true
               ) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if u == SyntaxScannerASCII.apostrophe,
               let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.apostrophe) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if SyntaxScannerASCII.isDigit(u), let range = SyntaxScannerHelpers.scanNumber(&scanner) {
                tokens.append(SyntaxToken(range: range, kind: .number))
                continue
            }
            if SyntaxScannerASCII.isIdentStart(u), let range = SyntaxScannerHelpers.scanIdentifier(&scanner) {
                let word = SyntaxScannerHelpers.substring(scanner, range: range)
                if keywords.contains(word) {
                    tokens.append(SyntaxToken(range: range, kind: .keyword))
                } else if let first = word.unicodeScalars.first, first.value >= 0x41, first.value <= 0x5A {
                    tokens.append(SyntaxToken(range: range, kind: .type))
                }
                continue
            }

            scanner.advance()
        }

        return tokens
    }
}
