import UIKit

/// Shows the controls of a `KeyboardBar` in the iPad's shortcut bar, beside the
/// word suggestions. UIKit keeps the item objects it is given, so they are made
/// once and changed when the state changes.
@MainActor
final class ShortcutBar {
    private let groups: () -> [[KeyboardBarItem]]
    private var current: [String: KeyboardBarItem] = [:]
    private var buttons: [String: UIBarButtonItem] = [:]

    init(groups: @escaping () -> [[KeyboardBarItem]]) {
        self.groups = groups
    }

    func makeGroups() -> [UIBarButtonItemGroup] {
        let result = groups().map { items in
            UIBarButtonItemGroup(barButtonItems: items.map(makeButton), representativeItem: nil)
        }
        reload()
        return result
    }

    func reload() {
        for item in groups().joined() {
            current[item.id] = item
            guard let button = buttons[item.id] else { continue }
            button.image = UIImage(systemName: item.symbol)
            button.isEnabled = item.isEnabled
            button.isSelected = item.isActive
            button.menu = item.menu
            button.accessibilityLabel = item.label
            button.accessibilityValue = item.value
        }
    }

    private func makeButton(_ item: KeyboardBarItem) -> UIBarButtonItem {
        let id = item.id
        let press = item.action.map { _ in
            UIAction { [weak self] _ in self?.current[id]?.action?() }
        }
        let button = UIBarButtonItem(primaryAction: press, menu: item.menu)
        if item.isProminent { button.style = .done }
        button.accessibilityIdentifier = id
        buttons[id] = button
        return button
    }
}
