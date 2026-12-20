import Foundation
import MarkdownCore
import PlatformKit

/// Manual SQL tokenizer. Recognizes `--` and `/* */` comments, single-quoted
/// string literals, numbers, and SQL keywords (matched case-insensitively, as
/// SQL keywords are not case-sensitive). Double-quoted identifiers are treated
/// as strings for a glanceable result.
public enum SQLSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["sql", "mysql", "postgresql", "postgres", "plsql", "sqlite"]

    /// Stored lowercased; scanned words are lowercased before lookup.
    private static let keywords: Set<String> = [
        "select", "from", "where", "insert", "into", "values", "update", "set",
        "delete", "create", "alter", "drop", "table", "view", "index", "trigger",
        "join", "inner", "left", "right", "outer", "full", "cross", "on", "as",
        "and", "or", "not", "null", "is", "in", "like", "between", "exists",
        "group", "by", "having", "order", "asc", "desc", "limit", "offset",
        "union", "all", "distinct", "case", "when", "then", "else", "end",
        "primary", "key", "foreign", "references", "default", "unique", "check",
        "constraint", "add", "column", "database", "schema", "grant", "revoke",
        "begin", "commit", "rollback", "transaction", "with", "returning",
        "true", "false", "int", "integer", "varchar", "text", "boolean", "date",
        "timestamp", "numeric", "decimal", "float", "char", "count", "sum",
        "avg", "min", "max", "coalesce", "cast", "if", "exists"
    ]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.dash, scanner.peek(1) == SyntaxScannerASCII.dash {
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
            if u == SyntaxScannerASCII.apostrophe,
               let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.apostrophe) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if u == SyntaxScannerASCII.quote,
               let range = SyntaxScannerHelpers.scanQuotedString(&scanner, quote: SyntaxScannerASCII.quote) {
                tokens.append(SyntaxToken(range: range, kind: .string))
                continue
            }
            if SyntaxScannerASCII.isDigit(u), let range = SyntaxScannerHelpers.scanNumber(&scanner) {
                tokens.append(SyntaxToken(range: range, kind: .number))
                continue
            }
            if SyntaxScannerASCII.isIdentStart(u), let range = SyntaxScannerHelpers.scanIdentifier(&scanner) {
                let word = SyntaxScannerHelpers.substring(scanner, range: range).lowercased()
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
