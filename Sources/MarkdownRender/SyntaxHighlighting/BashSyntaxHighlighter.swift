import Foundation
import MarkdownCore
import PlatformKit

/// Manual Bash / shell tokenizer. Recognizes `#` line comments, single and
/// double-quoted strings, numeric literals, a hardcoded keyword list, and
/// `$variable` / `${variable}` references as attributes.
public enum BashSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = [
        "bash",
        "sh",
        "shell",
        "zsh",
        "ksh",
        "console",
        "shell-session",
        "shellscript"
    ]

    private static let keywords: Set<String> = [
        "if", "then", "else", "elif", "fi", "case", "esac", "for", "select",
        "while", "until", "do", "done", "in", "function", "time", "coproc",
        "return", "exit", "break", "continue", "local", "export", "readonly",
        "declare", "typeset", "unset", "shift", "set", "alias", "unalias",
        "source", "eval", "true", "false"
    ]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.hash {
                let prev = scanner.index == 0 ? nil : scanner.units[scanner.index - 1]
                let isStandalone = prev.map { c -> Bool in
                    c == SyntaxScannerASCII.space || c == SyntaxScannerASCII.tab
                        || SyntaxScannerASCII.isLineBreak(c) || c == SyntaxScannerASCII.semicolon
                } ?? true
                if isStandalone {
                    let start = scanner.index
                    let range = SyntaxScannerHelpers.scanToLineEnd(&scanner, start: start)
                    tokens.append(SyntaxToken(range: range, kind: .comment))
                    continue
                }
            }
            if u == SyntaxScannerASCII.quote,
               let range = SyntaxScannerHelpers.scanQuotedString(
                   &scanner,
                   quote: SyntaxScannerASCII.quote,
                   allowsNewlines: true
               ) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if u == SyntaxScannerASCII.apostrophe,
               let range = SyntaxScannerHelpers.scanQuotedString(
                   &scanner,
                   quote: SyntaxScannerASCII.apostrophe,
                   allowsNewlines: true,
                   honorsEscapes: false
               ) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if u == SyntaxScannerASCII.dollar, let next = scanner.peek(1) {
                let start = scanner.index
                if next == 0x7B { // '{'
                    scanner.advance(2)
                    while let c = scanner.peek(), c != 0x7D, !SyntaxScannerASCII.isLineBreak(c) {
                        scanner.advance()
                    }
                    if scanner.peek() == 0x7D { scanner.advance() }
                    tokens.append(SyntaxToken(
                        range: NSRange(location: start, length: scanner.index - start),
                        kind: .attribute
                    ))
                    continue
                }
                if SyntaxScannerASCII.isIdentStart(next) {
                    scanner.advance()
                    _ = SyntaxScannerHelpers.scanIdentifier(&scanner)
                    tokens.append(SyntaxToken(
                        range: NSRange(location: start, length: scanner.index - start),
                        kind: .attribute
                    ))
                    continue
                }
            }
            if SyntaxScannerASCII.isDigit(u),
               let range = SyntaxScannerHelpers.scanNumber(&scanner) {
                tokens.append(SyntaxToken(range: range, kind: .number))
                continue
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
