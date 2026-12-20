import Foundation

/// For call sites and relative ordering in source-level performance checks.
/// Whitespace is insignificant here, so use the original text for string literals.
struct SwiftSourceProbe {
    private let compact: String

    init(_ relativePath: String) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
        compact = source.split(whereSeparator: \.isNewline)
            .filter { !$0.drop(while: \.isWhitespace).hasPrefix("//") }
            .joined()
            .filter { !$0.isWhitespace }
    }

    func range(of fragment: String) -> Range<String.Index>? {
        compact.range(of: fragment.filter { !$0.isWhitespace }, options: .literal)
    }

    func contains(_ fragment: String) -> Bool {
        range(of: fragment) != nil
    }
}
