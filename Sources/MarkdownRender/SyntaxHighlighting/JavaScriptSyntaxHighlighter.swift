import Foundation
import MarkdownCore
import PlatformKit

/// Manual JavaScript / TypeScript tokenizer. Recognizes `//` and `/* */`
/// comments, single/double/backtick strings, numeric literals, a union of JS
/// and TS keywords, and capitalized identifiers as types.
public enum JavaScriptSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["javascript", "js", "typescript", "ts", "jsx", "tsx", "node", "mjs", "cjs"]

    private static let keywords: Set<String> = [
        "var", "let", "const", "function", "return", "if", "else", "for",
        "while", "do", "switch", "case", "default", "break", "continue",
        "new", "delete", "typeof", "instanceof", "in", "of", "void", "this",
        "super", "class", "extends", "import", "export", "from", "as",
        "async", "await", "yield", "try", "catch", "finally", "throw",
        "null", "undefined", "true", "false", "static", "get", "set",
        "public", "private", "protected", "readonly", "abstract", "interface",
        "type", "enum", "namespace", "module", "declare", "implements",
        "keyof", "infer", "is", "satisfies", "never", "unknown", "any"
    ]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.slash, scanner.peek(1) == SyntaxScannerASCII.slash {
                let start = scanner.index
                let range = SyntaxScannerHelpers.scanToLineEnd(&scanner, start: start)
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
            if u == SyntaxScannerASCII.apostrophe,
               let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.apostrophe) {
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
                } else if let first = word.unicodeScalars.first,
                          first.value >= 0x41 && first.value <= 0x5A {
                    tokens.append(SyntaxToken(range: range, kind: .type))
                }
                continue
            }

            scanner.advance()
        }

        return tokens
    }
}
