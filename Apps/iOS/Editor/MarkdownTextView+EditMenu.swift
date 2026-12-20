import UIKit

/// Adds rendered-text copy and Bold/Italic/Link to the system text-selection edit menu (the
/// long-press/right-click menu offering Cut/Copy/Paste) — most useful with an
/// external keyboard attached, where the on-screen formatting toolbar isn't
/// shown. `UITextView` already owns its own `UIEditMenuInteraction`; this
/// feeds it via the dedicated override point rather than installing a second,
/// competing interaction.
extension MarkdownTextView {
    override func editMenu(for textRange: UITextRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard selectedRange.length > 0 else {
            return UIMenu(children: suggestedActions)
        }
        let formatting = UIMenu(options: .displayInline, children: [
            UIAction(title: NSLocalizedString("Bold", comment: "")) { [weak self] _ in self?.onToggleBold?() },
            UIAction(title: NSLocalizedString("Italic", comment: "")) { [weak self] _ in self?.onToggleItalic?() },
            UIAction(title: NSLocalizedString("Link", comment: "")) { [weak self] _ in self?.onInsertLink?() },
        ])
        guard markedTextRange == nil else { return UIMenu(children: suggestedActions + [formatting]) }
        let plain = UIAction(
            title: L("Copy as Plain Text"),
            image: UIImage(systemName: "doc.on.doc")
        ) { [weak self] _ in
            self?.copyPlainTextCommand()
        }
        let actions = insertingAfterCopy(plain, into: suggestedActions) ?? (suggestedActions + [plain])
        return UIMenu(children: actions + [formatting])
    }

    /// UIKit can put Copy directly in the menu or in an inline group.
    private func insertingAfterCopy(_ action: UIAction, into elements: [UIMenuElement]) -> [UIMenuElement]? {
        for (i, element) in elements.enumerated() {
            if let command = element as? UICommand, command.action == #selector(copy(_:)) {
                var result = elements
                result.insert(action, at: i + 1)
                return result
            }
            if let menu = element as? UIMenu, menu.options.contains(.displayInline),
               let children = insertingAfterCopy(action, into: menu.children) {
                var result = elements
                result[i] = menu.replacingChildren(children)
                return result
            }
        }
        return nil
    }
}
