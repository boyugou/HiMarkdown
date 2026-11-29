import Foundation

/// Removes the `com.apple.quarantine` extended attribute from a file the app
/// just wrote.
///
/// When Hi Markdown runs unnotarized, macOS launches it as a *quarantined*
/// process and then propagates `com.apple.quarantine` to every file that
/// process creates (atomic writes create a new inode, which inherits it). Left
/// in place, opening a saved document — or an exported file — in any app later
/// triggers Gatekeeper's "Apple could not verify … is free of malware" prompt,
/// making the user's own files look dangerous.
///
/// The user explicitly created or edited these files inside the editor, so the
/// editor must not leave its own quarantine on them. This is a no-op when the
/// attribute is absent (the notarized build, or a non-quarantined run).
enum FileQuarantine {
    private static let attributeName = "com.apple.quarantine"

    static func remove(from url: URL) {
        guard url.isFileURL else { return }
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return }
            // ENOATTR (no such attribute) and other failures are intentionally
            // ignored: a file with no quarantine is the common, healthy case.
            _ = removexattr(path, attributeName, 0)
        }
    }
}
