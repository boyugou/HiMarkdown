import Foundation
import MarkdownCore
import PlatformKit

/// Manual TOML / INI tokenizer. Recognizes `#` comments, `[section]` and
/// `[[array]]` table headers (as keywords), `key =` assignments (key as an
/// attribute), single/double quoted strings, numbers, and `true`/`false`.
/// Line-aware like the YAML highlighter; "good enough for a glance," not a full
/// TOML parser.
public enum TOMLSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["toml", "ini"]

    private static let leftBracket: unichar = 0x5B   // [
    private static let equals: unichar = 0x3D        // =

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []
        var atLineStart = true

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if SyntaxScannerASCII.isLineBreak(u) {
                scanner.advance()
                atLineStart = true
                continue
            }
            if u == SyntaxScannerASCII.space || u == SyntaxScannerASCII.tab {
                scanner.advance()
                continue
            }
            if u == SyntaxScannerASCII.hash {
                tokens.append(SyntaxToken(
                    range: SyntaxScannerHelpers.scanToLineEnd(&scanner, start: scanner.index),
                    kind: .comment
                ))
                atLineStart = false
                continue
            }
            if u == SyntaxScannerASCII.quote, let range = SyntaxScannerHelpers.scanQuotedString(
                &scanner,
                quote: SyntaxScannerASCII.quote
            ) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                atLineStart = false
                continue
            }
            if u == SyntaxScannerASCII.apostrophe, let range = SyntaxScannerHelpers.scanQuotedString(
                &scanner,
                quote: SyntaxScannerASCII.apostrophe
            ) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                atLineStart = false
                continue
            }

            if atLineStart {
                if u == leftBracket {
                    // Table header `[section]` / `[[array]]`: keyword to end of
                    // the bracketed run (stop before a trailing comment).
                    let start = scanner.index
                    while let c = scanner.peek(), !SyntaxScannerASCII.isLineBreak(c), c != SyntaxScannerASCII.hash {
                        scanner.advance()
                    }
                    tokens.append(SyntaxToken(
                        range: NSRange(location: start, length: scanner.index - start),
                        kind: .keyword
                    ))
                    atLineStart = false
                    continue
                }
                if isKeyStart(u) {
                    let start = scanner.index
                    while let c = scanner.peek(), isKeyCharacter(c) { scanner.advance() }
                    let runRange = NSRange(location: start, length: scanner.index - start)
                    var lookahead = scanner.index
                    while lookahead < scanner.units.count,
                          scanner.units[lookahead] == SyntaxScannerASCII.space || scanner
                              .units[lookahead] == SyntaxScannerASCII.tab {
                        lookahead += 1
                    }
                    if lookahead < scanner.units.count, scanner.units[lookahead] == equals {
                        tokens.append(SyntaxToken(range: runRange, kind: .attribute))  // key
                    }
                    atLineStart = false
                    continue
                }
                atLineStart = false
            }

            if SyntaxScannerASCII.isDigit(u), let range = SyntaxScannerHelpers.scanNumber(&scanner) {
                tokens.append(SyntaxToken(range: range, kind: .number))
                continue
            }
            if SyntaxScannerASCII.isIdentStart(u), let range = SyntaxScannerHelpers.scanIdentifier(&scanner) {
                let word = SyntaxScannerHelpers.substring(scanner, range: range)
                if word == "true" || word == "false" {
                    tokens.append(SyntaxToken(range: range, kind: .keyword))
                }
                continue
            }

            scanner.advance()
        }

        return tokens
    }

    private static func isKeyStart(_ u: unichar) -> Bool {
        SyntaxScannerASCII.isIdentStart(u) || SyntaxScannerASCII.isDigit(u)
    }

    private static func isKeyCharacter(_ u: unichar) -> Bool {
        SyntaxScannerASCII.isIdentContinue(u) || u == SyntaxScannerASCII.dash || u == SyntaxScannerASCII.dot
    }
}
