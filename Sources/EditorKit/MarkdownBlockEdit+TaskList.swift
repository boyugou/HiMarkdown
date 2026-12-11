import Foundation
import MarkdownCore
import MarkdownRender

public extension MarkdownBlockEditor {
    static func taskListCompletionEdit(text: String, characterLocation: Int) -> MarkdownBlockEdit? {
        taskListCompletionEdit(text: text, characterLocation: characterLocation, requiresCheckboxHit: true)
    }

    static func taskListCompletionEditOnLine(text: String, characterLocation: Int) -> MarkdownBlockEdit? {
        taskListCompletionEdit(text: text, characterLocation: characterLocation, requiresCheckboxHit: false)
    }

    private static func taskListCompletionEdit(
        text: String,
        characterLocation: Int,
        requiresCheckboxHit: Bool
    ) -> MarkdownBlockEdit? {
        let source = text as NSString
        guard let marker = taskMarker(onLineAt: characterLocation, in: source),
              !requiresCheckboxHit || NSLocationInRange(characterLocation, marker.checkboxRange) else { return nil }

        return MarkdownBlockEdit(
            replacementRange: marker.stateRange,
            replacementString: marker.isCompleted ? " " : "x",
            selectedRangeAfterEdit: NSRange(location: marker.stateRange.location, length: 0)
        )
    }

    static func taskMarker(onLineAt location: Int, in source: NSString) -> MarkdownTaskListMarker? {
        guard source.length > 0, location >= 0, location <= source.length else { return nil }
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        let content = lineContentRange(in: source, lineRange: line)
        let quote = MarkdownBlockquote.markerRun(atLineStart: content.location, in: source)
        let start = min(NSMaxRange(quote.range), NSMaxRange(content))
        let inner = NSRange(location: start, length: NSMaxRange(content) - start)
        return MarkdownTaskListMarker(in: source, line: inner)
    }

    static func taskMarkerIsLiteral(_ range: NSRange, in document: ParsedMarkdown) -> Bool {
        if document.overlapsLiteralSource(range) { return true }
        let source = document.source as NSString
        let line = source.lineRange(for: range)
        guard MarkdownBlockquote.markerRun(atLineStart: line.location, in: source).depth > 0 else { return false }
        return MarkdownFencedCodePaste.containsQuotedCode(
            at: range.location, source: source,
            sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        )
    }
}
