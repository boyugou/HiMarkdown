import EditorKit
import MarkdownExport
import UIKit
import UniformTypeIdentifiers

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
        lazy var literal = typingRegion(at: textView.selectedRange.location) != nil
        // Some apps copy a link as an address only, without text.
        if !literal, let address = MarkdownLinkPaste.address(in: plain ?? board.url?.absoluteString),
           pasteLink(address: address) { return true }
        let fragment = html.flatMap { literal ? nil : HTMLToMarkdown.convertFragment($0) }
        if let fragment, fragment.containsTable {
            if fragment.markdown.hasPrefix("|") { insertMarkdownTable(fragment.markdown) }
            else { pasteSanitized(fragment.markdown) }
            return true
        }
        if let typed,
           let table = MarkdownTablePaste.tableMarkdown(fromPasteboardText: typed, explicitFormat: true),
           !literal {
            insertMarkdownTable(table)
            return true
        }
        if let onPasteImage, let image = Self.clipboardImage(from: board) {
            onPasteImage(image)
            return true
        }
        if typed == nil, let plain,
           let table = MarkdownTablePaste.tableMarkdown(fromPasteboardText: plain, explicitFormat: false),
           !literal {
            insertMarkdownTable(table)
            return true
        }
        if let text = fragment?.markdown ?? plain { pasteSanitized(text); return true }
        return false
    }

    private static func clipboardImage(from board: UIPasteboard) -> MarkdownPastedImage? {
        for identifier in board.types where UTType(identifier)?.conforms(to: .image) == true {
            if let data = board.data(forPasteboardType: identifier), let image = MarkdownPastedImage(data: data) {
                return image
            }
        }
        guard board.hasImages, let png = board.image?.pngData() else { return nil }
        return MarkdownPastedImage(data: png)
    }

    private func insertMarkdownTable(_ table: String) {
        guard let edit = MarkdownTablePaste.insertionEdit(
            table: table,
            in: textView.textStorage.string as NSString,
            selection: textView.selectedRange
        ) else { return }
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: edit.selectedRangeAfterEdit
        )
    }

    /// Inserts pasted text, first dropping invisible C0/C1/DEL control bytes
    /// that would otherwise land verbatim in the source (the same sanitizer the
    /// macOS plain-paste path runs). Routed through the programmatic-edit path
    /// rather than insertText so it bypasses the structured-typing handlers — a
    /// pasted "*" or "- " stays literal instead of auto-pairing or continuing a
    /// list. Tab/LF/CR are preserved.
    func pasteSanitized(_ raw: String) {
        commitActiveCellEditor()
        let range = textView.selectedRange
        let source = textView.textStorage.string as NSString
        guard MarkdownBlockEditor.isValidSelectionRange(range, in: source) else { return }
        let plain = MarkdownPasteSanitizer.stripInvisibleControlCharacters(raw)
        let sanitized = MarkdownListItemCode.pasted(plain, over: range, in: source) ?? plain
        if replaceSelectedLines(in: range, with: sanitized) { return }
        if replaceFormattedSelection(in: range, with: sanitized) { return }
        apply(
            replacementRange: range,
            replacementString: sanitized,
            selectedAfter: NSRange(location: range.location + (sanitized as NSString).length, length: 0)
        )
    }

    /// Sanitize-inserts `raw` at a specific source `location` (not the current
    /// caret) — the editor's drag-and-drop path uses this to drop plain text
    /// where it was released. Clamps the location into range, then runs the same
    /// invisible-control-byte sanitizer `pasteSanitized(_:)` applies.
    func pasteSanitizedAtDropLocation(_ raw: String, at location: NSRange) {
        let offset = commitActiveCellEditor(preservingLocation: location.location)
        let source = textView.textStorage.string as NSString
        let clamped = NSRange(location: min(max(0, offset), source.length), length: 0)
        guard MarkdownBlockEditor.isValidSelectionRange(clamped, in: source) else { return }
        textView.selectedRange = clamped
        pasteSanitized(raw)
    }
}
