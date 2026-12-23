import UIKit

/// Shows the controls of a `KeyboardBar` in the iPad's shortcut bar, beside the
/// word suggestions. UIKit keeps the item objects it is given, so they are made
/// once and changed when the state changes.
@MainActor
final class ShortcutBar {
    struct Group {
        var items: [KeyboardBarItem]
        /// Stands for the others where there is no room. Beside the word suggestions a
        /// small iPad has 150 points on each side, and UIKit makes the controls narrower
        /// than a finger if a group cannot become one control.
        var summary: KeyboardBarItem?
    }

    private let groups: () -> [Group]
    private var current: [String: KeyboardBarItem] = [:]
    private var buttons: [String: UIBarButtonItem] = [:]

    init(groups: @escaping () -> [Group]) {
        self.groups = groups
    }

    func makeGroups() -> [UIBarButtonItemGroup] {
        let result = groups().map { group in
            UIBarButtonItemGroup(
                barButtonItems: group.items.map { makeButton($0, key: $0.id) },
                representativeItem: group.summary.map { makeButton($0, key: Self.summaryKey($0)) }
            )
        }
        reload()
        return result
    }

    func reload() {
        for group in groups() {
            for item in group.items { update(item, key: item.id) }
            if let summary = group.summary { update(summary, key: Self.summaryKey(summary)) }
        }
    }

    /// A summary is often one of the controls of its group, with more in its menu.
    private static func summaryKey(_ item: KeyboardBarItem) -> String { item.id + ".summary" }

    private func update(_ item: KeyboardBarItem, key: String) {
        current[key] = item
        guard let button = buttons[key] else { return }
        button.image = UIImage(systemName: item.symbol)
        button.isEnabled = item.isEnabled
        button.isSelected = item.isActive
        button.menu = item.menu
        button.accessibilityLabel = item.label
        button.accessibilityValue = item.value
    }

    private func makeButton(_ item: KeyboardBarItem, key: String) -> UIBarButtonItem {
        let press = item.action.map { _ in
            UIAction { [weak self] _ in self?.current[key]?.action?() }
        }
        let button = UIBarButtonItem(primaryAction: press, menu: item.menu)
        if item.isProminent { button.style = .done }
        button.accessibilityIdentifier = item.id
        buttons[key] = button
        return button
    }
}
