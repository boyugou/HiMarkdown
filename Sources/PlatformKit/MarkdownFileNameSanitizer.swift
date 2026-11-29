import Foundation

/// Reduces a name that arrived from outside the process (another device's Handoff, a share
/// sheet's filename field) to one safe path component.
public enum MarkdownFileNameSanitizer {
    /// Replaces path separators, the volume separator, and control characters with spaces, drops
    /// words made only of dots (a `..` step), trims leading dots from the first word (so the file
    /// is not hidden), and collapses whitespace runs. Returns "" when nothing usable remains, so
    /// the caller applies its default name.
    public static func component(_ name: String) -> String {
        let illegal: Set<Character> = ["/", ":", "\\", "\u{0}"]
        let spaced = String(name.map { illegal.contains($0) || $0.isNewline ? " " : $0 })
        var words = spaced.trimmingCharacters(in: .whitespaces)
            .split(separator: " ", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { !$0.allSatisfy { $0 == "." } }
        guard var first = words.first else { return "" }
        while first.hasPrefix(".") { first.removeFirst() }
        words[0] = first
        return words.joined(separator: " ")
    }
}
