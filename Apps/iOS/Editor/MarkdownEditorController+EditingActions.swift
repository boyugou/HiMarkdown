import EditorKit
import MarkdownCore
import UIKit

/// The commands behind the editing controls and what they show.
extension MarkdownEditorController {
    func perform(_ action: EditingAction) {
        switch action {
        case .heading(let level): setHeadingLevel(level)
        case .body: makeBodyText()
        case .quote: toggleBlockquote()
        case .codeStyle: toggleCodeBlockStyle()
        case .bulletedList: toggleBulletList()
        case .numberedList: toggleNumberedList()
        case .taskList: toggleTaskList()
        case .outdent: indentSelection(.outdent)
        case .indent: indentSelection(.indent)
        case .bold: toggleInlineStyle(.strong)
        case .italic: toggleInlineStyle(.emphasis)
        case .underline: toggleUnderline()
        case .strikethrough: toggleInlineStyle(.strikethrough)
        case .highlight: toggleInlineStyle(.highlight)
        case .code: toggleInlineStyle(.code)
        case .table: insertTable()
        case .noteLink:
            if onNeedsFolderForNames?() == true { return }
            applyInlineEdit { MarkdownInlineEditor.wikilinkEdit(text: $0, selectedRange: $1) }
            wikilinkNames.update(isWriting: true)
        case .codeBlock: insertCodeBlock()
        case .math: insertMath()
        case .footnote: insertFootnote()
        case .callout(let kind): toggleCallout(kind)
        case .divider: insertThematicBreak()
        case .undo:
            textView.undoManager?.undo()
            applyRendering(preservingSelection: true)
        case .redo:
            textView.undoManager?.redo()
            applyRendering(preservingSelection: true)
        // These open a sheet. Nothing has been written yet.
        case .image: onRequestImageInsertion?(); return
        case .link: editLink(); return
        }
        Haptics.created()
    }

    func editingState() -> EditingState {
        let source = textView.textStorage.string as NSString
        let caret = min(textView.selectedRange.location, source.length)
        var state = EditingState()
        state.availability = formatAvailability
        if state.availability?.isProse == true {
            let line = MarkdownBlockEditor.lineType(at: caret, in: source)
            state.headingLevel = line.headingLevel
            state.isQuote = line.isQuoted
            state.list = switch line.list {
            case .task: .taskList
            case .bulleted: .bulletedList
            case .numbered: .numberedList
            case nil: nil
            }
        }
        state.isCodeBlock = typingRegion(at: caret) == .codeBlock
        state.inlineStyles = inlineStylesAtCaret()
        state.canUndo = textView.undoManager?.canUndo == true
        zzLog("state \(state.canUndo) first \(textView.isFirstResponder) cell \(activeCellField != nil)")
        state.canRedo = textView.undoManager?.canRedo == true
        return state
    }

    private func inlineStylesAtCaret() -> Set<EditingAction> {
        let caret = min(textView.selectedRange.location, textView.textStorage.length)
        let parsed = parseCache.current()
        return EditingState.styles(at: caret, in: parsed.document.spans)
            .union(EditingState.styles(at: caret, in: parsed.nestedEmphasis))
            // Chosen, but without a letter typed in it yet.
            .union((pendingInlineFormat?.format.styles ?? []).compactMap(EditingAction.init))
    }
}
