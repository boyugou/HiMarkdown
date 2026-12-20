import AppKit

struct MarkdownDocumentOutputSnapshot: Sendable {
    let source: String
    let documentURL: URL?
    let workspaceFolderURL: URL?
    let syntaxOptions: MarkdownSyntaxOptions

    var imageBaseURL: URL? { documentURL?.deletingLastPathComponent() }
}

extension MarkdownTextViewContainer {
    /// Capture the document before a dialog takes focus. A live cell draft is
    /// included through the same source edit used when the cell commits.
    func documentOutputSnapshot() -> MarkdownDocumentOutputSnapshot {
        textView.finishFormattedComposition()
        textView.commitInputMethodComposition()
        return MarkdownDocumentOutputSnapshot(
            source: documentOutputSource(), documentURL: documentURL,
            workspaceFolderURL: workspaceImageAccess?.folderURL, syntaxOptions: syntaxOptions
        )
    }

    private func documentOutputSource() -> String {
        guard let field = textView.activeTableCellField, !field.didCommit,
              let context = field.editContext, let input = field.currentEditor() as? NSTextView else {
            return textView.string
        }
        let version = textVersion
        let draft = field.acceptEditingText(in: input)
        let source = textView.string
        guard textVersion == version, textView.activeTableCellField === field, !field.didCommit,
              !draft.isLiterallyEqual(to: context.initialText),
              let edit = textView.tableCellSourceEdit(
                  at: context.carrierLocation,
                  row: context.sourceRow,
                  column: context.column,
                  draft: draft,
                  quotedSourceRange: context.quotedSourceRange
              )
        else { return source }
        return (source as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }
}
