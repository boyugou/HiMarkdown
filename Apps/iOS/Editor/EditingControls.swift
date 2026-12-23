import EditorKit
import MarkdownCore
import UIKit

/// The formatting controls around the keyboard. An iPhone has a bar above the
/// keyboard and a panel of text styles that takes the keyboard's place. An iPad
/// has a shortcut bar with room for them beside the word suggestions, and a key
/// that hides the keyboard.
@MainActor
final class EditingControls: NSObject {
    private unowned let controller: MarkdownEditorController
    private var textView: MarkdownTextView { controller.textView }
    private(set) var state = EditingState()

    private(set) lazy var bar = KeyboardBar(
        pageColor: { [weak self] in self?.textView.backgroundColor },
        items: { [weak self] isRoomy in self?.barItems(isRoomy: isRoomy) ?? [] }
    )
    private lazy var shortcuts = ShortcutBar { [weak self] in self?.shortcutGroups() ?? [] }
    /// The system's own Undo stays dimmed after a change that the editor made for
    /// the person, such as the next marker of a list.
    private lazy var history = ShortcutBar { [weak self] in
        guard let self else { return [] }
        return [.init(items: [item(.undo), item(.redo)])]
    }

    private let usesShortcutBar: Bool

    private let panelModel = TextStylePanelModel()
    private(set) var panel: TextStyleInputView?
    /// The height of the keys alone, by the shape of the window.
    private var keyboardHeights: [Bool: CGFloat] = [:]

    init(controller: MarkdownEditorController, idiom: UIUserInterfaceIdiom = UIDevice.current.userInterfaceIdiom) {
        self.controller = controller
        usesShortcutBar = idiom == .pad
        super.init()
        if usesShortcutBar {
            textView.inputAssistantItem.leadingBarButtonGroups = history.makeGroups()
            textView.inputAssistantItem.trailingBarButtonGroups = shortcuts.makeGroups()
        } else {
            textView.inputAccessoryView = bar
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardDidShow), name: UIResponder.keyboardDidShowNotification, object: nil
        )
    }

    /// Call when the text, the selection or the undo history changed.
    func refresh() {
        let current = controller.editingState()
        guard current != state else { return }
        state = current
        if usesShortcutBar {
            history.reload()
            shortcuts.reload()
        } else {
            bar.reload()
            if panel != nil { panelModel.state = state }
        }
    }

    private func perform(_ action: EditingAction) { controller.perform(action) }

    // MARK: - Bar

    private func shortcutGroups() -> [ShortcutBar.Group] {
        var styles = styleItem()
        styles.action = nil
        styles.menu = styleMenu(words: [.underline, .strikethrough, .highlight, .code])
        var allStyles = styles
        allStyles.menu = styleMenu(words: EditingAction.inlineStyles)
        allStyles.isActive = styles.isActive || !state.inlineStyles.isEmpty
        var allLists = listItem(active: state.list)
        allLists.menu = UIMenu(children: [section(EditingAction.lists), section([.outdent, .indent])])
        return [
            .init(items: [styles, item(.bold), item(.italic)], summary: allStyles),
            .init(
                items: [
                    item(.taskList), listItem(active: state.list == .taskList ? nil : state.list),
                    item(.outdent), item(.indent)
                ],
                summary: allLists
            ),
            .init(items: [insertItem()])
        ]
    }

    private func barItems(isRoomy: Bool) -> [KeyboardBarItem] {
        let bold = item(.bold), italic = item(.italic)
        let outdent = item(.outdent), indent = item(.indent)
        let insert = insertItem()
        var undo = item(.undo)
        let hide = KeyboardBarItem(
            id: "editor.hideKeyboard", symbol: "keyboard.chevron.compact.down",
            label: NSLocalizedString("Hide Keyboard", comment: ""),
            action: { [weak self] in self?.textView.resignFirstResponder() }
        )
        if isRoomy {
            return [
                styleItem(), bold, italic, item(.strikethrough), item(.code), item(.taskList), item(.bulletedList),
                item(.numberedList), outdent, indent, insert, undo, item(.redo), hide
            ]
        }
        undo.menu = UIMenu(children: [menuAction(.undo), menuAction(.redo)])
        undo.isEnabled = state.canUndo || state.canRedo
        // Inside a list, the three controls in the middle are about the list.
        let middle = state.list.map { [listItem(active: $0), outdent, indent] }
            ?? [italic, item(.taskList), listItem(active: nil)]
        return [styleItem(), bold] + middle + [insert, undo, hide]
    }

    private func item(_ action: EditingAction) -> KeyboardBarItem {
        KeyboardBarItem(
            id: "editor.\(action)", symbol: action.symbol, label: action.title,
            isActive: state.isActive(action), isEnabled: state.allows(action),
            action: { [weak self] in self?.perform(action) }
        )
    }

    private func styleItem() -> KeyboardBarItem {
        let isOpen = panel != nil
        return KeyboardBarItem(
            id: "editor.styles", symbol: isOpen ? "keyboard" : "textformat",
            label: isOpen
                ? NSLocalizedString("Show Keyboard", comment: "")
                : NSLocalizedString("Text Styles", comment: ""),
            value: isOpen ? nil : state.styleName,
            isActive: !isOpen && (state.headingLevel > 0 || state.isQuote || state.isCodeBlock),
            action: { [weak self] in self?.toggleStylePanel() }
        )
    }

    private func insertItem() -> KeyboardBarItem {
        KeyboardBarItem(
            id: "editor.insert", symbol: "plus", label: NSLocalizedString("Insert", comment: ""), menu: insertMenu()
        )
    }

    private func listItem(active: EditingAction?) -> KeyboardBarItem {
        KeyboardBarItem(
            id: "editor.list", symbol: (active ?? .bulletedList).symbol,
            label: NSLocalizedString("List", comment: ""), value: active?.title,
            isActive: active != nil, isEnabled: state.allows(.bulletedList), menu: listMenu()
        )
    }

    // MARK: - Menus

    private func menuAction(_ action: EditingAction) -> UIAction {
        UIAction(
            title: action.title, image: UIImage(systemName: action.symbol),
            attributes: state.allows(action) ? [] : .disabled, state: state.isActive(action) ? .on : .off
        ) { [weak self] _ in self?.perform(action) }
    }

    private func section(_ actions: [EditingAction], size: UIMenu.ElementSize = .large) -> UIMenu {
        let menu = UIMenu(options: .displayInline, children: actions.map(menuAction))
        menu.preferredElementSize = size
        return menu
    }

    private func listMenu() -> UIMenu {
        UIMenu(title: NSLocalizedString("List", comment: ""), children: EditingAction.lists.map(menuAction))
    }

    private func insertMenu() -> UIMenu {
        let callouts = UIMenu(
            title: NSLocalizedString("Callout", comment: ""), image: UIImage(systemName: "exclamationmark.bubble"),
            children: MarkdownBlock.AlertKind.allCases.map { menuAction(.callout($0)) }
        )
        let blocks = UIMenu(
            options: .displayInline,
            children: [menuAction(.codeBlock), menuAction(.math), menuAction(.footnote), callouts, menuAction(.divider)]
        )
        return UIMenu(children: [section([.image, .table, .link], size: .medium), blocks])
    }

    /// The panel's choices for the shortcut bar, which has no room to show them.
    private func styleMenu(words: [EditingAction]) -> UIMenu {
        UIMenu(children: [
            section(EditingAction.textStyles), section(EditingAction.blockStyles), section(words)
        ])
    }

    // MARK: - Style panel

    private func toggleStylePanel() {
        if panel == nil {
            panelModel.state = state
            let isLandscape = isLandscape
            panel = TextStyleInputView(
                model: panelModel, height: keyboardHeights[isLandscape] ?? (isLandscape ? 200 : 290)
            ) { [weak self] in self?.perform($0) }
        } else {
            panel = nil
        }
        showPanel()
    }

    /// The keyboard comes back with the next edit session, as people expect.
    func editingDidEnd() {
        guard panel != nil else { return }
        panel = nil
        showPanel()
    }

    private func showPanel() {
        textView.inputView = panel
        textView.reloadInputViews()
        if !usesShortcutBar { bar.reload() }
    }

    private var isLandscape: Bool {
        textView.window.map { $0.bounds.width > $0.bounds.height } ?? false
    }

    @objc private func keyboardDidShow(_ note: Notification) {
        guard !usesShortcutBar, panel == nil, textView.isFirstResponder,
              let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        else { return }
        let keys = frame.height - KeyboardBar.height
        // With a hardware keyboard only the bar is left. The panel then takes its usual height.
        if keys > 120 { keyboardHeights[isLandscape] = keys }
    }
}
