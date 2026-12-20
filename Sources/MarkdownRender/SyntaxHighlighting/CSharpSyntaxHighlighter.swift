import Foundation
import MarkdownCore
import PlatformKit

/// Manual C# tokenizer. Recognizes `//` (and `///` doc) and `/* */` comments,
/// regular / verbatim (`@"…"`) / interpolated (`$"…"`) strings, character
/// literals, numbers, the keyword list (including the built-in type aliases like
/// `int`/`string`), and PascalCase identifiers as types.
public enum CSharpSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["csharp", "cs", "c#", "dotnet"]

    private static let keywords: Set<String> = [
        "abstract", "as", "base", "bool", "break", "byte", "case", "catch",
        "char", "checked", "class", "const", "continue", "decimal", "default",
        "delegate", "do", "double", "else", "enum", "event", "explicit", "extern",
        "false", "finally", "fixed", "float", "for", "foreach", "goto", "if",
        "implicit", "in", "int", "interface", "internal", "is", "lock", "long",
        "namespace", "new", "null", "object", "operator", "out", "override",
        "params", "private", "protected", "public", "readonly", "ref", "return",
        "sbyte", "sealed", "short", "sizeof", "stackalloc", "static", "string",
        "struct", "switch", "this", "throw", "true", "try", "typeof", "uint",
        "ulong", "unchecked", "unsafe", "ushort", "using", "virtual", "void",
        "volatile", "while", "var", "async", "await", "dynamic", "nameof", "when",
        "yield", "get", "set", "value", "record", "init", "with", "global", "where"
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
            // `@"…"`, `$"…"`, `$@"…"`, `@$"…"` string prefixes.
            if (u == SyntaxScannerASCII.at || u == SyntaxScannerASCII.dollar),
               let range = scanPrefixedString(&scanner) {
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

    /// Scans a `@`/`$`-prefixed string literal (in any order) when the prefix is
    /// immediately followed by a double quote, returning the range covering the
    /// prefix and the quoted body. Returns nil (without advancing) when the
    /// prefix is not a string — e.g. a verbatim identifier `@class`.
    private static func scanPrefixedString(_ scanner: inout SyntaxScanner) -> NSRange? {
        let start = scanner.index
        var look = 1
        if let second = scanner.peek(look),
           (second == SyntaxScannerASCII.at || second == SyntaxScannerASCII.dollar) {
            look += 1
        }
        guard scanner.peek(look) == SyntaxScannerASCII.quote else { return nil }
        scanner.advance(look)
        guard SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.quote) != nil else {
            scanner.index = start
            return nil
        }
        return NSRange(location: start, length: scanner.index - start)
    }
}
