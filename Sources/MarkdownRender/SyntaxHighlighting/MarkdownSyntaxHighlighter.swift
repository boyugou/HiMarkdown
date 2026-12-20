import Foundation
import MarkdownCore
import PlatformKit

/// Manual Markdown tokenizer for fenced ` ```markdown ` blocks. Treats ATX
/// headings as keywords, inline `` ` `` spans as strings, and block-quote /
/// list markers as punctuation. Intentionally minimal — full Markdown
/// rendering is the surrounding editor's job; this is just enough visual
/// distinction to make embedded examples scannable.
public enum MarkdownSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["markdown", "md", "mkd", "mdown"]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []
        var atLineStart = true

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if atLineStart {
                // Skip leading whitespace but stay at "line start" for marker
                // detection.
                var lookahead = scanner.index
                while lookahead < scanner.units.count {
                    let c = scanner.units[lookahead]
                    if c == SyntaxScannerASCII.space || c == SyntaxScannerASCII.tab {
                        lookahead += 1
                    } else {
                        break
                    }
                }
                if lookahead < scanner.units.count {
                    let c = scanner.units[lookahead]
                    if c == SyntaxScannerASCII.hash {
                        let start = lookahead
                        var end = lookahead
                        while end < scanner.units.count, scanner.units[end] == SyntaxScannerASCII.hash {
                            end += 1
                        }
                        scanner.index = end
                        let range = SyntaxScannerHelpers.scanToLineEnd(&scanner, start: start)
                        tokens.append(SyntaxToken(range: range, kind: .keyword))
                        atLineStart = true
                        continue
                    }
                    if c == SyntaxScannerASCII.gt {
                        tokens.append(SyntaxToken(range: NSRange(location: lookahead, length: 1), kind: .punctuation))
                    } else if c == SyntaxScannerASCII.dash || c == 0x2A || c == 0x2B {
                        if lookahead + 1 < scanner.units.count,
                           scanner.units[lookahead + 1] == SyntaxScannerASCII.space {
                            tokens.append(SyntaxToken(
                                range: NSRange(location: lookahead, length: 1),
                                kind: .punctuation
                            ))
                        }
                    }
                }
            }

            if u == SyntaxScannerASCII.backtick {
                if let range = SyntaxScannerHelpers.scanQuotedString(
                    &scanner,
                    quote: SyntaxScannerASCII.backtick,
                    allowsNewlines: false,
                    honorsEscapes: false
                ) {
                    tokens.append(SyntaxToken(range: range, kind: .string))
                    atLineStart = false
                    continue
                }
            }

            atLineStart = SyntaxScannerASCII.isLineBreak(u)
            scanner.advance()
        }

        return tokens
    }
}
