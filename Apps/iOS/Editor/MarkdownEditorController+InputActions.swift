import EditorKit
import MarkdownCore
import UIKit
import UniformTypeIdentifiers

extension MarkdownEditorController {
    func configureInputActions() {
        textView.onContentWidthChange = { [weak self] in
            self?.applyRendering(preservingSelection: true)
        }
        textView.onTableCellViewportChange = { [weak self] contentWidthChanged in
            self?.reflowActiveCellEditor(rebuildGrid: contentWidthChanged)
        }
        textView.onLayout = { [weak self] in self?.wikilinkNames.place() }
        // Hardware-keyboard formatting shortcuts (⌘B / ⌘I / ⌘K).
        textView.onToggleBold = { [weak self] in self?.toggleInlineStyle(.strong) }
        textView.onToggleItalic = { [weak self] in self?.toggleInlineStyle(.emphasis) }
        textView.onPaste = { [weak self] board in self?.paste(from: board) ?? false }
        textView.onInsertLink = { [weak self] in self?.editLink() }
        textView.onCheckboxTap = { [weak self] index in
            guard let self else { return false }
            let target = self.commitActiveCellEditor(preservingLocation: index)
            return self.toggleCheckbox(atCharacterIndex: target)
        }
        textView.onTableTap = { [weak self] point in
            self?.beginTableCellEdit(at: point) ?? false
        }
        textView.onTableLongPress = { [weak self] point in
            guard let self, self.beginTableCellEdit(at: point) else { return }
            self.activeCellField?.selectWordAtCaret()
        }
        textView.onReplaceSelection = { [weak self] text in
            guard let self else { return false }
            return self.replaceFormattedSelection(in: self.textView.selectedRange, with: text)
        }
        textView.onBeginComposition = { [weak self] in
            self?.prepareFormattedSelectionForComposition()
            self?.showComposedText()
        }
        textView.onTyping = { [weak self] in self?.wikilinkNames.update(isWriting: true) }
        textView.documentSearch = MarkdownDocumentSearch(controller: self)
        textView.onLinkTap = { [weak self] point in
            guard let self, let index = self.linkTapTarget(at: point) else { return false }
            let target = self.commitActiveCellEditor(preservingLocation: index)
            return self.openLink(atCharacterIndex: target)
        }
        textView.linkTapGate = { [weak self] point in
            self?.linkTapTarget(at: point) != nil
        }
        textView.onTOCTap = { [weak self] point in
            self?.scrollToTableOfContentsHeading(at: point) ?? false
        }
        textView.onAppearanceChange = { [weak self] in self?.traitAppearanceChanged() }
        textView.onAccessibilityToggleTask = { [weak self] in self?.toggleTaskCheckboxAtCaret() ?? false }
        textView.onAccessibilitySpokenValue = { [weak self] in self?.accessibilitySpokenValue() }
        textView.isFindInteractionEnabled = true
        textView.onCommand = { [weak self] command in
            guard let self else { return }
            switch command {
            case .copyPlainText: self.copySelectionAsPlainText()
            case .bold: self.toggleInlineStyle(.strong)
            case .italic: self.toggleInlineStyle(.emphasis)
            case .underline: self.toggleUnderline()
            case .inlineCode: self.toggleInlineStyle(.code)
            case .strikethrough: self.toggleInlineStyle(.strikethrough)
            case .highlight: self.toggleInlineStyle(.highlight)
            case .inlineMath: self.toggleInlineStyle(.inlineMath)
            case .codeBlock: self.insertCodeBlock()
            case .mathBlock: self.insertMathBlock()
            case .clearFormatting: self.clearFormatting()
            case .thematicBreak: self.insertThematicBreak()
            case .toggleComment: self.toggleComment()
            case .toggleTaskCheckbox: self.toggleTaskCheckboxAtCaret()
            case .bulletList: self.toggleBulletList()
            case .numberedList: self.toggleNumberedList()
            case .taskList: self.toggleTaskList()
            case .blockquote: self.toggleBlockquote()
            case .heading(let level): self.setHeadingLevel(level)
            case .indent: self.indentSelection(.indent)
            case .outdent: self.indentSelection(.outdent)
            case .find: self.presentSystemFind()
            case .newDocument: self.onRequestNewDocument?()
            case .export: self.onRequestExport?()
            case .zoomIn: self.increaseBodyFontSize()
            case .zoomOut: self.decreaseBodyFontSize()
            case .resetZoom: self.resetBodyFontSize()
            }
        }
        textView.placeholderText = NSLocalizedString("Start writing in Markdown…", comment: "")
    }

    private func copySelectionAsPlainText() {
        let range = textView.selectedRange
        guard textView.markedTextRange == nil, range.length > 0,
              MarkdownSelectionRangeValidator.isValid(range, sourceLength: textView.textStorage.length) else { return }
        let content = parseCache.textProjection().clipboardContent(in: [range])
        if content.isTabular {
            UIPasteboard.general.items = [[UTType.utf8PlainText.identifier: content.text,
                                           UTType.utf8TabSeparatedText.identifier: Data(content.text.utf8)]]
        } else {
            UIPasteboard.general.string = content.text
        }
    }

    // MARK: - Find

    /// Presents the system find/replace panel (iOS 16 find interaction).
    func presentSystemFind() {
        textView.findInteraction?.presentFindNavigator(showingReplace: true)
    }
}
