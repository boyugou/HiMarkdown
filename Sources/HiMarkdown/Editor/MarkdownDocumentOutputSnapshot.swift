import AppKit
import MarkdownExport

struct MarkdownDocumentOutputSnapshot: Sendable {
    let source: String
    let documentURL: URL?
    let syntaxOptions: MarkdownSyntaxOptions

    var imageBaseURL: URL? { documentURL?.deletingLastPathComponent() }
}

extension MarkdownTextViewContainer {
    /// Capture the document before a dialog takes focus. A live cell draft is
    /// included through the same source edit used when the cell commits.
    func documentOutputSnapshot() -> MarkdownDocumentOutputSnapshot {
        var source = textView.string
        if let field = textView.activeTableCellField, !field.didCommit,
           let context = field.editContext, let input = field.currentEditor() as? NSTextView,
           !input.string.isLiterallyEqual(to: context.initialText),
           let edit = textView.tableCellSourceEdit(at: context.carrierLocation, row: context.sourceRow,
                                                    column: context.column, draft: input.string,
                                                    quotedSourceRange: context.quotedSourceRange) {
            source = (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        }
        return MarkdownDocumentOutputSnapshot(source: source, documentURL: documentURL, syntaxOptions: syntaxOptions)
    }
}
