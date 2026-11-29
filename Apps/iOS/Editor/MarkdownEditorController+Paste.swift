import UIKit
import UniformTypeIdentifiers
import EditorKit
import MarkdownExport

extension MarkdownEditorController {
    /// Keep rich table formatting when available. A spreadsheet's TSV carries
    /// more structure than an HTML wrapper containing only a paragraph.
    func paste(from board: UIPasteboard) -> Bool {
        func text(for type: UTType) -> String? {
            guard board.contains(pasteboardTypes: [type.identifier]) else { return nil }
            if let data = board.data(forPasteboardType: type.identifier) {
                return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
            }
            return board.value(forPasteboardType: type.identifier) as? String
        }
        let html = text(for: .html)
        let typed = text(for: .utf8TabSeparatedText) ?? text(for: .tabSeparatedText)
        let plain = board.string ?? typed
        guard html != nil || plain != nil else { return false }
        lazy var literal = typingRegion(at: textView.selectedRange.location) != nil
        let fragment = html.flatMap { literal ? nil : HTMLToMarkdown.convertFragment($0) }
        if let fragment, fragment.containsTable {
            if fragment.markdown.hasPrefix("|") { insertMarkdownTable(fragment.markdown) }
            else { pasteSanitized(fragment.markdown) }
            return true
        }
        if let data = typed ?? plain,
           let table = MarkdownTablePaste.tableMarkdown(fromPasteboardText: data, explicitFormat: typed != nil),
           !literal {
            insertMarkdownTable(table)
            return true
        }
        if let text = fragment?.markdown ?? plain { pasteSanitized(text); return true }
        return false
    }

    private func insertMarkdownTable(_ table: String) {
        guard let edit = MarkdownTablePaste.insertionEdit(table: table, in: textView.textStorage.string as NSString,
                                                          selection: textView.selectedRange) else { return }
        apply(replacementRange: edit.replacementRange, replacementString: edit.replacementString,
              selectedAfter: edit.selectedRangeAfterEdit)
    }
}
