import Foundation
import MarkdownCore
import PlatformKit

/// Manual JSON tokenizer. Recognizes double-quoted strings, numeric literals,
/// and the three JSON keywords `true`, `false`, `null`. Object keys (strings
/// followed by `:`) are emitted as attributes rather than plain strings.
public enum JSONSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["json", "json5", "jsonc"]

    private static let keywords: Set<String> = ["true", "false", "null"]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.quote,
               let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.quote) {
                var cursor = scanner.index
                while cursor < scanner.units.count {
                    let next = scanner.units[cursor]
                    if next == SyntaxScannerASCII.space || next == SyntaxScannerASCII.tab {
                        cursor += 1
                    } else {
                        break
                    }
                }
                let kind: SyntaxToken
                    .Kind = (cursor < scanner.units.count && scanner.units[cursor] == SyntaxScannerASCII.colon)
                    ? .attribute
                    : .string
                tokens.append(SyntaxToken(range: range, kind: kind))
                continue
            }
            if SyntaxScannerASCII
                .isDigit(u) ||
                (u == SyntaxScannerASCII.dash && scanner.peek(1).map(SyntaxScannerASCII.isDigit) == true) {
                let start = scanner.index
                if u == SyntaxScannerASCII.dash { scanner.advance() }
                if let _ = SyntaxScannerHelpers.scanNumber(&scanner) {
                    let range = NSRange(location: start, length: scanner.index - start)
                    tokens.append(SyntaxToken(range: range, kind: .number))
                    continue
                }
            }
            if SyntaxScannerASCII.isIdentStart(u),
               let range = SyntaxScannerHelpers.scanIdentifier(&scanner) {
                let word = SyntaxScannerHelpers.substring(scanner, range: range)
                if keywords.contains(word) {
                    tokens.append(SyntaxToken(range: range, kind: .keyword))
                }
                continue
            }

            scanner.advance()
        }

        return tokens
    }
}
