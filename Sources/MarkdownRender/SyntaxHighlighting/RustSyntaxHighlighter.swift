import Foundation
import MarkdownCore
import PlatformKit

/// Manual Rust tokenizer. Recognizes `//` and `/* */` comments, string,
/// raw-string (`r"…"`, `r#"…"#`, `br#"…"#`) and character literals, numbers,
/// Rust keywords, and capitalized identifiers as types. A leading `'` is
/// disambiguated: `'x'` / `'\n'` is a character literal (string), while `'a` is
/// a lifetime, whose `'` is skipped so the name is not mis-scanned as an
/// unterminated string. Raw strings honor their `#` hash count, so an embedded
/// `"` does not terminate the literal early.
public enum RustSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["rust", "rs"]

    private static let keywords: Set<String> = [
        "as", "async", "await", "break", "const", "continue", "crate", "dyn",
        "else", "enum", "extern", "false", "fn", "for", "if", "impl", "in",
        "let", "loop", "match", "mod", "move", "mut", "pub", "ref", "return",
        "self", "Self", "static", "struct", "super", "trait", "true", "type",
        "union", "unsafe", "use", "where", "while", "macro_rules"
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
            if let range = scanRawString(&scanner) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if u == SyntaxScannerASCII.quote,
               let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.quote) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if u == SyntaxScannerASCII.apostrophe {
                // Character literal only when it closes within a couple of chars;
                // otherwise it is a lifetime — skip the `'` and let the name scan.
                let isEscaped = scanner.peek(1) == SyntaxScannerASCII.backslash
                let isSingleChar = scanner.peek(2) == SyntaxScannerASCII.apostrophe
                if (isEscaped || isSingleChar),
                   let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.apostrophe) {
                    tokens.append(SyntaxToken(range: range, kind: .string))
                    continue
                }
                scanner.advance()  // lifetime tick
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

    /// Scans a Rust raw string starting at the cursor — `r"…"`, `r#"…"#`,
    /// `r##"…"##`, and the byte-string forms `br"…"`/`br#"…"#` — returning its
    /// range, or `nil` if the cursor is not at a raw-string opener (leaving the
    /// scanner untouched). The literal ends at the first `"` followed by exactly
    /// the opening number of `#`, so embedded quotes are preserved.
    private static func scanRawString(_ scanner: inout SyntaxScanner) -> NSRange? {
        guard let u = scanner.peek() else { return nil }
        // Optional `b` byte-string prefix, then the required `r`.
        var prefix = 0
        if u == SyntaxScannerASCII.lowerB, scanner.peek(1) == SyntaxScannerASCII.lowerR {
            prefix = 2
        } else if u == SyntaxScannerASCII.lowerR {
            prefix = 1
        } else {
            return nil
        }
        var hashes = 0
        while scanner.peek(prefix + hashes) == SyntaxScannerASCII.hash { hashes += 1 }
        guard scanner.peek(prefix + hashes) == SyntaxScannerASCII.quote else { return nil }

        let start = scanner.index
        scanner.advance(prefix + hashes + 1)  // past prefix, hashes, opening quote
        while !scanner.isAtEnd {
            if scanner.peek() == SyntaxScannerASCII.quote,
               (0..<hashes).allSatisfy({ scanner.peek(1 + $0) == SyntaxScannerASCII.hash }) {
                scanner.advance(1 + hashes)  // past closing quote and its hashes
                break
            }
            scanner.advance()
        }
        return NSRange(location: start, length: scanner.index - start)
    }
}
