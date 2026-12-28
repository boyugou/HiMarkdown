import AppKit
import Combine

/// Whether a window can take the Close commands. Settings and Acknowledgements
/// publish no focused values, so the menu follows AppKit's key window.
@MainActor
final class KeyWindowModel: ObservableObject {
    static let shared = KeyWindowModel()

    @Published private(set) var isAvailable = false
    private var changes: AnyCancellable?

    init(
        center: NotificationCenter = .default,
        keyWindow: @escaping @MainActor () -> NSWindow? = { NSApp?.keyWindow }
    ) {
        changes = center.publisher(for: NSWindow.didBecomeKeyNotification)
            .merge(with: center.publisher(for: NSWindow.didResignKeyNotification))
            // The next window becomes key after the last one resigned.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                let isAvailable = keyWindow() != nil
                if self?.isAvailable != isAvailable { self?.isAvailable = isAvailable }
            }
    }
}
