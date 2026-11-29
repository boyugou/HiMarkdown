import UIKit
import EditorKit
import UniformTypeIdentifiers
import MarkdownRender

/// Keeps the grid's text inset while editing. Its accessory actions target the
/// cell; inheriting the document toolbar would format the underlying caret.
final class TableCellField: UITextView, UITextViewDelegate {
    var context: MarkdownEditorController.TableCellContext?
    var onCommit: ((TableCellField) -> Void)?
    var onCancel: (() -> Void)?
    var onNavigate: ((Bool) -> Void)?
    /// Covers the frozen reading text outside a viewport-limited editor.
    let readingMask = UIView()
    var horizontalTextInset: CGFloat = 0 { didSet { setNeedsLayout() } }
    var minimumVerticalInset: CGFloat = 0 { didSet { setNeedsLayout() } }
    private var revealCaretAfterEdit = false

    override func layoutSubviews() {
        let horizontal = min(horizontalTextInset, bounds.width / 2)
        if textContainerInset.left != horizontal || textContainerInset.right != horizontal {
            textContainerInset.left = horizontal
            textContainerInset.right = horizontal
        }
        super.layoutSubviews()
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        // A trailing Return has its own editable line even before it has a glyph.
        let height = max(font?.lineHeight ?? 0, used.maxY, layoutManager.extraLineFragmentRect.maxY)
        let vertical = max(minimumVerticalInset, (bounds.height - height) / 2)
        if abs(textContainerInset.top - vertical) > 0.01 || abs(textContainerInset.bottom - vertical) > 0.01 {
            textContainerInset.top = vertical
            textContainerInset.bottom = vertical
            // UIKit updates contentSize for the new insets in its next layout.
            setNeedsLayout()
            return
        }
        if revealCaretAfterEdit {
            revealCaretAfterEdit = false
            if height + 2 * vertical > bounds.height, isFirstResponder,
               let selection = selectedTextRange, selection.isEmpty {
                let caret = caretRect(for: selection.end)
                if caret.maxY > bounds.maxY {
                    let lastOffset = max(0, contentSize.height - bounds.height)
                    let offset = min(lastOffset, caret.maxY + minimumVerticalInset - bounds.height)
                    setContentOffset(CGPoint(x: contentOffset.x, y: offset), animated: false)
                } else if caret.minY < bounds.minY {
                    setContentOffset(CGPoint(x: contentOffset.x, y: max(0, caret.minY - minimumVerticalInset)), animated: false)
                }
            }
        }
    }

    override func paste(_ sender: Any?) {
        let board = UIPasteboard.general
        let plain = board.string ?? board.data(forPasteboardType: UTType.utf8TabSeparatedText.identifier)
            .flatMap { String(data: $0, encoding: .utf8) }
        guard let plain, let selection = selectedTextRange else { super.paste(sender); return }
        replace(selection, withText: MarkdownTablePaste.sanitizeForSingleCell(plain))
    }

    override var keyCommands: [UIKeyCommand]? {
        guard markedTextRange == nil else { return super.keyCommands }
        let tab = UIKeyCommand(action: #selector(tabForward), input: "\t")
        let backtab = UIKeyCommand(action: #selector(tabBackward), input: "\t", modifierFlags: .shift)
        tab.wantsPriorityOverSystemBehavior = true
        backtab.wantsPriorityOverSystemBehavior = true
        let escape = UIKeyCommand(action: #selector(cancelEditing), input: UIKeyCommand.inputEscape)
        let commit = UIKeyCommand(action: #selector(commitEditing), input: "\r")
        commit.wantsPriorityOverSystemBehavior = true
        let lineBreak = UIKeyCommand(action: #selector(insertCellBreak), input: "\r", modifierFlags: .shift)
        lineBreak.wantsPriorityOverSystemBehavior = true
        return [tab, backtab, escape, commit, lineBreak] + (super.keyCommands ?? [])
    }

    @objc private func commitEditing() {
        guard markedTextRange == nil else { return }
        onCommit?(self)
    }

    @objc private func insertCellBreak() {
        guard markedTextRange == nil, let selection = selectedTextRange else { return }
        replace(selection, withText: "\n")
    }

    @objc private func tabForward() {
        guard markedTextRange == nil else { return }
        onNavigate?(true)
    }

    @objc private func tabBackward() {
        guard markedTextRange == nil else { return }
        onNavigate?(false)
    }

    @objc private func cancelEditing() {
        guard markedTextRange == nil else { return }
        onCancel?()
    }

    init(frame: CGRect) {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer()
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        container.lineBreakMode = MarkdownTableGridLayout.cellLineBreakMode
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        super.init(frame: frame, textContainer: container)
        delegate = self
        textContainerInset = .zero
        contentInsetAdjustmentBehavior = .never
        alwaysBounceVertical = false
        showsHorizontalScrollIndicator = false
        accessibilityIdentifier = "table-cell.editor"
        readingMask.isUserInteractionEnabled = false
        // Cell input is plain Markdown text; smart substitutions would change
        // literal quotes and delimiters before the source edit is applied.
        smartDashesType = .no
        smartQuotesType = .no
        smartInsertDeleteType = .no
        let cancel = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.onCancel?() })
        cancel.accessibilityIdentifier = "table-cell.cancel"
        let done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            self.onCommit?(self)
        })
        done.accessibilityIdentifier = "table-cell.done"
        inputAccessoryView = TableCellAccessoryView(cancel: cancel, done: done)
    }

    required init?(coder: NSCoder) { fatalError("unused") }

    override func removeFromSuperview() {
        readingMask.removeFromSuperview()
        super.removeFromSuperview()
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        inputAccessoryView?.tintColor = tintColor
    }

    func textViewDidChange(_ textView: UITextView) {
        revealCaretAfterEdit = true
        setNeedsLayout()
    }
    func textViewDidEndEditing(_ textView: UITextView) { onCommit?(self) }
}

/// Native toolbar buttons can extend beyond a 44pt toolbar on current iOS.
/// Give them room above the screen edge when a hardware keyboard is connected.
private final class TableCellAccessoryView: UIView {
    init(cancel: UIBarButtonItem, done: UIBarButtonItem) {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 64))
        autoresizingMask = .flexibleWidth
        let toolbar = UIToolbar()
        let space = UIBarButtonItem(systemItem: .flexibleSpace)
        func placeActions(for width: UIUserInterfaceSizeClass) {
            // The accessory can span both iPad panes. Keep its two cell actions
            // together on the document side of the split in a regular width.
            toolbar.items = width == .regular ? [space, cancel, done] : [cancel, space, done]
        }
        placeActions(for: traitCollection.horizontalSizeClass)
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (view: TableCellAccessoryView, _: UITraitCollection) in
            placeActions(for: view.traitCollection.horizontalSizeClass)
        }
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(toolbar)
        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            toolbar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14)
        ])
    }

    required init?(coder: NSCoder) { fatalError("unused") }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 64) }
}
