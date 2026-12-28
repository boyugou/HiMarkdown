import EditorKit
import MarkdownCore
import UIKit

/// The controls while a table cell is edited, in the place of the document's:
/// what can be done to the table and to the words of the cell, the way to the
/// next cell, and how to leave.
@MainActor
final class TableCellControls {
    private unowned let field: TableCellField
    var allowsHistory: (_ redo: Bool) -> Bool = { _ in false }
    var allowsTableCommand: (MarkdownTableCommand) -> Bool = { _ in false }
    var onTableCommand: (MarkdownTableCommand) -> Void = { _ in }

    private lazy var bar = KeyboardBar(
        pageColor: { [weak self] in self?.field.superview?.backgroundColor },
        items: { [weak self] isRoomy in self?.barItems(isRoomy: isRoomy) ?? [] }
    )
    private let keyboard: OnScreenKeyboard
    private lazy var shortcuts = ShortcutBar(keyboard: keyboard) { [weak self] isRoomy in
        self?.shortcutControls(isRoomy: isRoomy) ?? .init(leading: [], trailing: [])
    }

    private let usesShortcutBar: Bool

    init(
        field: TableCellField, idiom: UIUserInterfaceIdiom = UIDevice.current.userInterfaceIdiom,
        keyboard: OnScreenKeyboard = .shared
    ) {
        self.field = field
        self.keyboard = keyboard
        usesShortcutBar = idiom == .pad
    }

    func install() {
        if usesShortcutBar {
            shortcuts.install(in: field.inputAssistantItem)
        } else {
            field.inputAccessoryView = bar
        }
    }

    func refresh() {
        if usesShortcutBar {
            shortcuts.reload()
        } else {
            bar.reload()
        }
    }

    func tintColorDidChange() {
        if !usesShortcutBar { bar.tintColor = field.tintColor }
    }

    private func shortcutControls(isRoomy: Bool) -> ShortcutBar.Controls {
        // The system's own Undo ends with the cell. This one goes on to the document.
        let leading = [[undoItem(), redoItem()], [cancelItem()]]
        var table = tableItem()
        let styles = styleItem()
        guard isRoomy else {
            table.menu = UIMenu(children: [tableCommands(), UIMenu(
                title: styles.label, image: UIImage(systemName: styles.symbol), children: styles.menu?.children ?? []
            )])
            return .init(leading: leading, trailing: [[table], [nextItem()], [doneItem()]])
        }
        return .init(leading: leading, trailing: [[table, styles], [previousItem(), nextItem()], [doneItem()]])
    }

    private func barItems(isRoomy: Bool) -> [KeyboardBarItem] {
        if isRoomy {
            return [tableItem()] + EditingAction.inlineStyles.map(styleItem)
                + [previousItem(), nextItem(), undoItem(), redoItem(), cancelItem(), doneItem()]
        }
        var undo = undoItem()
        let redo = redoItem()
        undo.isEnabled = undo.isEnabled || redo.isEnabled
        undo.menu = UIMenu(children: [undoItem(), redo].map { item in
            UIAction(
                title: item.label, image: UIImage(systemName: item.symbol),
                attributes: item.isEnabled ? [] : .disabled
            ) { _ in item.action?() }
        })
        return [tableItem(), styleItem(), previousItem(), nextItem(), undo, cancelItem(), doneItem()]
    }

    // MARK: - Items

    private func tableItem() -> KeyboardBarItem {
        KeyboardBarItem(
            id: "table-cell.table", symbol: "tablecells", label: NSLocalizedString("Table", comment: ""),
            menu: UIMenu(children: [tableCommands()])
        )
    }

    /// Which commands apply is a question to the whole table, so it is asked when the menu opens.
    private func tableCommands() -> UIMenuElement {
        UIDeferredMenuElement.uncached { [weak self] show in
            guard let self else { return show([]) }
            show(MarkdownTableCommand.menu(
                alignment: field.context?.alignment ?? .none,
                allows: { [weak self] in self?.allowsTableCommand($0) == true },
                perform: { [weak self] in self?.onTableCommand($0) }
            ).children)
        }
    }

    private func styleItem() -> KeyboardBarItem {
        let active = field.inlineStyles
        return KeyboardBarItem(
            id: "table-cell.styles", symbol: "textformat", label: NSLocalizedString("Text Styles", comment: ""),
            isActive: !active.isEmpty,
            menu: UIMenu(children: EditingAction.inlineStyles.map { action in
                UIAction(
                    title: action.title, image: UIImage(systemName: action.symbol),
                    state: active.contains(action) ? .on : .off
                ) { [weak self] _ in self?.field.toggle(action) }
            })
        )
    }

    private func styleItem(_ action: EditingAction) -> KeyboardBarItem {
        KeyboardBarItem(
            id: "table-cell.\(action)", symbol: action.symbol, label: action.title,
            isActive: field.inlineStyles.contains(action),
            action: { [weak self] in self?.field.toggle(action) }
        )
    }

    private func previousItem() -> KeyboardBarItem {
        let isFirst = field.context.map { $0.displayRow == 0 && $0.displayColumn == 0 } ?? true
        return KeyboardBarItem(
            id: "table-cell.previous", symbol: "chevron.backward",
            label: NSLocalizedString("Previous Cell", comment: ""), isEnabled: !isFirst,
            action: { [weak self] in self?.navigate(forward: false) }
        )
    }

    /// After the last cell comes a new row, as with Tab.
    private func nextItem() -> KeyboardBarItem {
        let isLast = field.context.map {
            $0.displayRow == $0.displayRowCount - 1 && $0.displayColumn == $0.columnCount - 1
        } ?? false
        return KeyboardBarItem(
            id: "table-cell.next", symbol: isLast ? "plus" : "chevron.forward",
            label: isLast
                ? NSLocalizedString("Insert Row Below", comment: "")
                : NSLocalizedString("Next Cell", comment: ""),
            action: { [weak self] in self?.navigate(forward: true) }
        )
    }

    private func undoItem() -> KeyboardBarItem { historyItem(.undo, redo: false) }
    private func redoItem() -> KeyboardBarItem { historyItem(.redo, redo: true) }

    private func historyItem(_ action: EditingAction, redo: Bool) -> KeyboardBarItem {
        let own = field.undoManager.map { redo ? $0.canRedo : $0.canUndo } ?? false
        return KeyboardBarItem(
            id: "table-cell.\(action)", symbol: action.symbol, label: action.title,
            isEnabled: own || field.isUnchanged && allowsHistory(redo),
            action: { [weak self] in self?.field.goThroughHistory(redo: redo) }
        )
    }

    private func cancelItem() -> KeyboardBarItem {
        KeyboardBarItem(
            id: "table-cell.cancel", symbol: "xmark", label: NSLocalizedString("Cancel", comment: ""),
            action: { [weak self] in self?.field.onCancel?() }
        )
    }

    private func doneItem() -> KeyboardBarItem {
        KeyboardBarItem(
            id: "table-cell.done", symbol: "checkmark", label: NSLocalizedString("Done", comment: ""),
            isProminent: true,
            action: { [weak self] in self.map { $0.field.onCommit?($0.field, .done) } }
        )
    }

    private func navigate(forward: Bool) {
        // A tap accepts the visible candidate, like Done. Hardware Tab belongs
        // to the input method while it is composing.
        if field.markedTextRange != nil { field.unmarkText() }
        field.onNavigate?(forward)
    }
}
