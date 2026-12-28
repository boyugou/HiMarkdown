import UIKit

/// Shows controls in the iPad's shortcut bar, on both sides of the word
/// suggestions. UIKit keeps the item objects it is given, so they are made once
/// and changed when the state changes.
///
/// UIKit can show a group as one control where there is no room, but it squeezes
/// all of them into that place when one of them changes. So this decides itself:
/// at most three controls on each side of the suggestions, which fits a small
/// iPad, and all of them in the bar of a hardware keyboard.
@MainActor
final class ShortcutBar: NSObject {
    struct Controls {
        var leading: [[KeyboardBarItem]]
        var trailing: [[KeyboardBarItem]]
    }

    private let controls: (_ isRoomy: Bool) -> Controls
    private let keyboard: OnScreenKeyboard
    private weak var bar: UITextInputAssistantItem?
    private var isRoomy = false
    private var current: [String: KeyboardBarItem] = [:]
    private var buttons: [String: UIBarButtonItem] = [:]

    init(keyboard: OnScreenKeyboard = .shared, controls: @escaping (_ isRoomy: Bool) -> Controls) {
        self.keyboard = keyboard
        self.controls = controls
    }

    func install(in bar: UITextInputAssistantItem) {
        self.bar = bar
        showControls()
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardDidChange), name: OnScreenKeyboard.didChange, object: keyboard
        )
    }

    func reload() {
        let controls = controls(isRoomy)
        for item in (controls.leading + controls.trailing).joined() { update(item) }
    }

    @objc private func keyboardDidChange() {
        if isRoomy == keyboard.showsKeys { showControls() }
    }

    private func showControls() {
        isRoomy = !keyboard.showsKeys
        current = [:]
        buttons = [:]
        let controls = controls(isRoomy)
        bar?.leadingBarButtonGroups = controls.leading.map(makeGroup)
        bar?.trailingBarButtonGroups = controls.trailing.map(makeGroup)
    }

    private func makeGroup(_ items: [KeyboardBarItem]) -> UIBarButtonItemGroup {
        UIBarButtonItemGroup(barButtonItems: items.map(makeButton), representativeItem: nil)
    }

    private func makeButton(_ item: KeyboardBarItem) -> UIBarButtonItem {
        let press = item.action.map { _ in
            UIAction { [weak self] _ in self?.current[item.id]?.action?() }
        }
        let button = UIBarButtonItem(primaryAction: press, menu: item.menu)
        if item.isProminent { button.style = .done }
        button.accessibilityIdentifier = item.id
        buttons[item.id] = button
        update(item)
        return button
    }

    private func update(_ item: KeyboardBarItem) {
        current[item.id] = item
        guard let button = buttons[item.id] else { return }
        button.image = UIImage(systemName: item.symbol)
        button.isEnabled = item.isEnabled
        button.isSelected = item.isActive
        // The bar belongs to the keyboard, which knows nothing of the app's color.
        button.tintColor = item.isActive || item.isProminent ? MarkdownAccent.currentColor : nil
        button.menu = item.menu
        button.accessibilityLabel = item.label
        button.accessibilityValue = item.value
    }
}

/// Whether the keys are on the screen. With a hardware keyboard only a bar of
/// shortcuts is.
@MainActor
final class OnScreenKeyboard: NSObject {
    static let shared = OnScreenKeyboard()
    static let didChange = Notification.Name("himarkdown.onScreenKeyboardDidChange")

    var showsKeys = true {
        didSet { if showsKeys != oldValue { NotificationCenter.default.post(name: Self.didChange, object: self) } }
    }

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil
        )
    }

    @objc private func keyboardWillShow(_ note: Notification) {
        guard let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue,
              let screen = (note.object as? UIScreen)?.bounds,
              let showsKeys = Self.showsKeys(frame: frame, screen: screen) else { return }
        self.showsKeys = showsKeys
    }

    /// The keys can be below the lower edge of the screen, with only the bar above
    /// it. A small keyboard that floats has no frame: then nothing is known.
    static func showsKeys(frame: CGRect, screen: CGRect) -> Bool? {
        let height = screen.intersection(frame).height
        return height > 0 ? height > 120 : nil
    }
}
