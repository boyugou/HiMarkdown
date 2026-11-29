import UIKit

/// Reaches the foreground scene's document browser from a context with no
/// scene of its own — an `AppIntent`'s `perform()` runs at the app-process
/// level, not scoped to a particular `UIScene`.
@MainActor
enum ActiveScene {
    static var workspace: WorkspaceSplitViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        let window = windows.first { $0.isKeyWindow } ?? windows.first
        return window?.rootViewController as? WorkspaceSplitViewController
    }
}
