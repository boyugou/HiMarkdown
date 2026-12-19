import Foundation

/// Reduces a name that arrived from outside the process (another device's Handoff, a share
/// sheet's filename field) to one safe path component.
public enum MarkdownFileNameSanitizer {
    /// Replaces path separators, the volume separator, and control characters with spaces, drops
    /// words made only of dots (a `..` step), trims leading dots from the first word (so the file
    /// is not hidden), and collapses whitespace runs. Returns "" when nothing usable remains, so
    /// the caller applies its default name.
    public static func component(_ name: String) -> String {
        // Inspect scalars: a combining mark can make a path separator or
        // leading dot part of a larger Character.
        var words = name.unicodeScalars.split { scalar in
            scalar == "/" || scalar == ":" || scalar == "\\" ||
                scalar.properties.isWhitespace || scalar.properties.generalCategory == .control
        }.filter { !$0.allSatisfy { $0 == "." } }
        guard let first = words.first else { return "" }
        words[0] = first.drop(while: { $0 == "." })
        return words.map(String.init).joined(separator: " ")
    }
}
