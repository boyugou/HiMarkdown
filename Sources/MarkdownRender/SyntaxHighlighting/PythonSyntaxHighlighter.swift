import Foundation
import PlatformKit
import MarkdownCore

/// Manual Python tokenizer. Recognizes `#` comments, single/double-quoted and
/// triple-quoted strings, numeric literals, a hardcoded keyword list, and a
/// small built-in type list.
public enum PythonSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["python", "py", "python3", "py3"]

    private static let keywords: Set<String> = [
        "False", "None", "True", "and", "as", "assert", "async", "await",
        "break", "class", "continue", "def", "del", "elif", "else", "except",
        "finally", "for", "from", "global", "if", "import", "in", "is",
        "lambda", "nonlocal", "not", "or", "pass", "raise", "return", "try",
        "while", "with", "yield", "match", "case"
    ]

    private static let builtinTypes: Set<String> = [
        "int", "float", "str", "bool", "list", "dict", "set", "tuple",
        "bytes", "bytearray", "frozenset", "complex", "object", "type"
    ]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.hash {
                let start = scanner.index
                let range = SyntaxScannerHelpers.scanToLineEnd(&scanner, start: start)
                tokens.append(SyntaxToken(range: range, kind: .comment))
                continue
            }
            if scanner.matches("\"\"\""),
               let range = SyntaxScannerHelpers.scanBlockComment(&scanner, open: "\"\"\"", close: "\"\"\"") {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if scanner.matches("'''"),
               let range = SyntaxScannerHelpers.scanBlockComment(&scanner, open: "'''", close: "'''") {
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
            if SyntaxScannerASCII.isDigit(u),
               let range = SyntaxScannerHelpers.scanNumber(&scanner) {
                tokens.append(SyntaxToken(range: range, kind: .number))
                continue
            }
            if u == SyntaxScannerASCII.at, let next = scanner.peek(1),
               SyntaxScannerASCII.isIdentStart(next) {
                let start = scanner.index
                scanner.advance()
                _ = SyntaxScannerHelpers.scanIdentifier(&scanner)
                let range = NSRange(location: start, length: scanner.index - start)
                tokens.append(SyntaxToken(range: range, kind: .attribute))
                continue
            }
            if SyntaxScannerASCII.isIdentStart(u),
               let range = SyntaxScannerHelpers.scanIdentifier(&scanner) {
                let word = SyntaxScannerHelpers.substring(scanner, range: range)
                if keywords.contains(word) {
                    tokens.append(SyntaxToken(range: range, kind: .keyword))
                } else if builtinTypes.contains(word) {
                    tokens.append(SyntaxToken(range: range, kind: .type))
                }
                continue
            }

            scanner.advance()
        }

        return tokens
    }
}
