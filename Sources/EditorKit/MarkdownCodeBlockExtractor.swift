import Foundation
import MarkdownCore

/// Extracts the content of the fenced code block surrounding a caret position,
/// used by the "Copy Code Block" command so a user can grab a snippet without
/// selecting around the fences.
public enum MarkdownCodeBlockExtractor {
    /// The content (the lines between the fences, excluding the fence lines and
    /// the language info string) of the fenced code block containing
    /// `cursorLocation`, or nil when the caret is not inside one. A caret at the
    /// very end of the block (just past the closing fence) still counts as
    /// inside, matching how the editor treats block boundaries. The code loses the
    /// indentation that it only has because its fence is indented.
    public static func codeBlockContent(
        text: String,
        cursorLocation: Int,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> String? {
        let parsed = MarkdownParser(syntaxOptions: syntaxOptions).parse(text)
        let source = text as NSString
        for block in parsed.blocks {
            guard case .fencedCodeBlock = block.kind else { continue }
            guard NSLocationInRange(cursorLocation, block.sourceRange)
                || cursorLocation == NSMaxRange(block.sourceRange) else { continue }
            let content = block.contentRange
            guard content.location != NSNotFound, NSMaxRange(content) <= source.length else { return "" }
            return block.fencedCodeText(in: source)
        }
        return nil
    }
}
