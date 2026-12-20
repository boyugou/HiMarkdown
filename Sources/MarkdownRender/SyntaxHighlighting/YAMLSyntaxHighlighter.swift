import Foundation
import MarkdownCore
import PlatformKit

/// Manual YAML tokenizer. Recognizes `#` comments, mapping keys (the text before
/// a `:` at the start of a line or list item) as attributes, single/double
/// quoted strings, numbers, and the common scalar keywords (`true`, `false`,
/// `null`, `yes`, `no`, …). Block structure beyond keys is left unstyled — the
/// target is "good enough for a glance," not a full YAML parser.
public enum YAMLSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["yaml", "yml"]

    private static let scalarKeywords: Set<String> = [
        "true", "false", "null", "yes", "no", "on", "off",
        "True", "False", "Null", "Yes", "No", "On", "Off",
        "TRUE", "FALSE", "NULL", "YES", "NO"
    ]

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
                scanner.advance()  // leading/inner whitespace; line-start state preserved
                continue
            }
            // `#` here is at line start or after whitespace we just skipped — a comment.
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
                // Leading `- ` list markers (possibly several) keep line-start state
                // so the key after them is still recognized.
                if u == SyntaxScannerASCII.dash, scanner.peek(1) == SyntaxScannerASCII.space {
                    scanner.advance(2)
                    continue
                }
                if scanner.matches("---") || scanner.matches("...") {
                    let start = scanner.index
                    scanner.advance(3)
                    tokens.append(SyntaxToken(range: NSRange(location: start, length: 3), kind: .keyword))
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
                    if lookahead < scanner.units.count, scanner.units[lookahead] == SyntaxScannerASCII.colon {
                        tokens.append(SyntaxToken(range: runRange, kind: .attribute))  // mapping key
                    } else if scalarKeywords.contains(SyntaxScannerHelpers.substring(scanner, range: runRange)) {
                        tokens.append(SyntaxToken(range: runRange, kind: .keyword))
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
                if scalarKeywords.contains(SyntaxScannerHelpers.substring(scanner, range: range)) {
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
