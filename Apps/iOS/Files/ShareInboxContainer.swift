import Foundation

/// The App Group both the share extension and the main app use to hand off
/// captured shares. The extension writes staged items into this group's
/// `Inbox/` subdirectory (via `ShareInboxWriter`), and the app drains them into
/// My Files on foreground (via `ShareInboxDrain`). Compiled into both targets so
/// they agree on the container location and the on-disk layout.
enum ShareInboxContainer {
    /// The App Group identifier. Must match the `com.apple.security.application-groups`
    /// entitlement on both the app and the extension target, and the group
    /// registered on the Apple Developer account before a signed device/archive
    /// build.
    static let appGroupIdentifier = "group.com.himarkdown.ios"

    static let itemReadyNotification = appGroupIdentifier + ".share-ready"

    /// The Inbox staging directory inside the App Group container, created on
    /// demand. `nil` only when the container is unreachable — the entitlement is
    /// missing or the group is not registered — so the caller can surface an
    /// error rather than fail silently.
    static func inboxDirectory(fileManager: FileManager = .default) -> URL? {
        guard let container = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else { return nil }
        return inbox(in: container, fileManager: fileManager)
    }

    /// The `Inbox/` subdirectory under a container root, created on demand.
    /// Split out from the App-Group lookup so the path derivation is testable
    /// against a temporary directory without an entitled container in the test
    /// process.
    static func inbox(in container: URL, fileManager: FileManager = .default) -> URL {
        let inbox = container.appendingPathComponent("Inbox", isDirectory: true)
        try? fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)
        return inbox
    }
}
