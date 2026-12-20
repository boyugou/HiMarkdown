import Foundation
import MarkdownCore
import PlatformKit

/// Manual C / C++ tokenizer. Recognizes `//` and `/* */` comments, string and
/// character literals, numbers, `#`-preprocessor directives (as attributes), a
/// union of C and C++ keywords, and capitalized identifiers as types.
public enum CFamilySyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["c", "cpp", "c++", "cc", "h", "hpp", "cxx", "h++", "hh"]

    private static let keywords: Set<String> = [
        // C
        "auto", "break", "case", "char", "const", "continue", "default", "do",
        "double", "else", "enum", "extern", "float", "for", "goto", "if", "int",
        "long", "register", "return", "short", "signed", "sizeof", "static",
        "struct", "switch", "typedef", "union", "unsigned", "void", "volatile",
        "while", "inline", "restrict", "_Bool",
        // C++
        "bool", "class", "namespace", "template", "typename", "public",
        "private", "protected", "virtual", "override", "final", "friend",
        "using", "new", "delete", "this", "nullptr", "true", "false", "try",
        "catch", "throw", "operator", "explicit", "constexpr", "noexcept",
        "mutable", "decltype", "static_cast", "dynamic_cast", "reinterpret_cast",
        "const_cast", "and", "or", "not"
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
            if u == SyntaxScannerASCII.hash, let next = scanner.peek(1), SyntaxScannerASCII.isIdentStart(next) {
                let start = scanner.index
                scanner.advance()
                _ = SyntaxScannerHelpers.scanIdentifier(&scanner)
                tokens.append(SyntaxToken(
                    range: NSRange(location: start, length: scanner.index - start),
                    kind: .attribute
                ))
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
