import Foundation
import MarkdownCore
import PlatformKit

/// Manual Kotlin tokenizer. Recognizes `//` and `/* */` comments, double-quoted
/// and triple-quoted (raw) strings, character literals, numbers, the keyword and
/// soft-keyword list, `@annotation` references as attributes, and capitalized
/// identifiers as types (covering built-in types like `Int`/`String` via the
/// same convention used for user classes).
public enum KotlinSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["kotlin", "kt", "kts"]

    private static let keywords: Set<String> = [
        "package", "import", "class", "interface", "object", "fun", "val", "var",
        "if", "else", "when", "for", "while", "do", "return", "break", "continue",
        "is", "as", "in", "throw", "try", "catch", "finally", "this", "super",
        "null", "true", "false", "typealias", "constructor", "init", "companion",
        "data", "sealed", "enum", "annotation", "inner", "override", "open",
        "final", "abstract", "private", "protected", "public", "internal",
        "lateinit", "by", "get", "set", "suspend", "vararg", "reified", "inline",
        "crossinline", "noinline", "operator", "infix", "tailrec", "external",
        "const", "expect", "actual", "out", "where"
    ]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.slash, scanner.peek(1) == SyntaxScannerASCII.slash {
                tokens.append(SyntaxToken(
                    range: SyntaxScannerHelpers.scanToLineEnd(&scanner, start: scanner.index),
                    kind: .comment
                ))
                continue
            }
            if u == SyntaxScannerASCII.slash, scanner.peek(1) == SyntaxScannerASCII.star,
               let range = SyntaxScannerHelpers.scanBlockComment(&scanner, open: "/*", close: "*/") {
                tokens.append(SyntaxToken(range: range, kind: .comment))
                continue
            }
            // Triple-quoted raw string (no escapes); scanned as an open/close run.
            if scanner.matches("\"\"\""),
               let range = SyntaxScannerHelpers.scanBlockComment(&scanner, open: "\"\"\"", close: "\"\"\"") {
                tokens.append(SyntaxToken(range: range, kind: .string))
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
            if SyntaxScannerASCII.isDigit(u), let range = SyntaxScannerHelpers.scanNumber(&scanner) {
                tokens.append(SyntaxToken(range: range, kind: .number))
                continue
            }
            if u == SyntaxScannerASCII.at, let next = scanner.peek(1), SyntaxScannerASCII.isIdentStart(next) {
                let start = scanner.index
                scanner.advance()
                _ = SyntaxScannerHelpers.scanIdentifier(&scanner)
                tokens.append(SyntaxToken(
                    range: NSRange(location: start, length: scanner.index - start),
                    kind: .attribute
                ))
                continue
            }
            if SyntaxScannerASCII.isIdentStart(u), let range = SyntaxScannerHelpers.scanIdentifier(&scanner) {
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
}
