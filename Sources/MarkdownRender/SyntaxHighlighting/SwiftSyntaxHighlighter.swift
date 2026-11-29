import Foundation
import PlatformKit
import MarkdownCore

/// Manual Swift tokenizer. Recognizes `//` and `/* */` comments, double-quoted
/// strings (plus the triple-quoted form), numeric literals, a hardcoded
/// keyword list, capitalized identifiers as types, and `@attribute` markers.
public enum SwiftSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["swift"]

    private static let keywords: Set<String> = [
        "import", "let", "var", "func", "struct", "class", "enum", "extension",
        "protocol", "if", "else", "guard", "switch", "case", "return", "for",
        "while", "do", "try", "throw", "throws", "rethrows", "async", "await",
        "public", "private", "internal", "fileprivate", "open", "static",
        "final", "override", "init", "deinit", "self", "Self", "nil", "true",
        "false", "as", "is", "in", "where", "break", "continue", "defer",
        "repeat", "typealias", "associatedtype", "subscript", "inout",
        "operator", "precedencegroup", "lazy", "mutating", "nonmutating",
        "convenience", "required", "weak", "unowned", "some", "any"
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
