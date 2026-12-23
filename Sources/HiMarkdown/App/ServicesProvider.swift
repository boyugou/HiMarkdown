import AppKit

/// Backs the `NSServices` entry declared in `Packaging/Info.plist`
/// ("New Markdown Document from Selection"), reachable from any app's
/// Services submenu when text is selected. `NSApplication.servicesProvider`
/// does not retain its target, so the instance is held strongly by
/// `AppDelegate`. AppKit dispatches Services messages on the main thread, so
/// this is `@MainActor`-isolated like the rest of the app's UI-facing code.
@objc @MainActor final class ServicesProvider: NSObject {
    /// Selector base name must match `Packaging/Info.plist`'s `NSMessage`
    /// entry for this service exactly.
    @objc func newDocumentFromSelection(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
            error.pointee = L("No text selection.") as NSString
            return
        }
        PendingServicesText.shared.enqueue(text)
        NotificationCenter.default.post(name: .newHiMarkdownDocumentFromSelection, object: text)
        DocumentWindows.shared.openWindowForWaitingContent()
        NSApp.activate(ignoringOtherApps: true)
    }
}
