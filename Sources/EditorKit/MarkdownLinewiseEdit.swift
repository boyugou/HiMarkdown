import Foundation
import MarkdownCore

/// Line-wise clipboard helper: when nothing is selected, Copy and Cut act on the
/// whole line the caret sits on — the behavior of most code editors (VS Code,
/// Sublime). The caller invokes this only for an empty selection.
public enum MarkdownLinewiseEdit {
    /// The full source line containing `cursorLocation`, including a trailing
    /// newline (the line's own, or the document's inferred newline when the line
    /// is the last and unterminated) so a line-wise paste reinserts a complete
    /// line. Returns nil when the document is empty.
    public static func lineCopyText(text: String, cursorLocation: Int) -> String? {
        let source = text as NSString
        guard source.length > 0 else { return nil }

        let location = min(max(0, cursorLocation), source.length - 1)
        let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
        var line = source.substring(with: lineRange)
        if !MarkdownLineEndingInference.hasTrailingLineEnding(line) {
            line += MarkdownLineEndingInference.inferredNewline(
                in: source, lineRange: lineRange, insertionLocation: lineRange.location
            )
        }
        return line
    }
}
