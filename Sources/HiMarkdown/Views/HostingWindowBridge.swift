import AppKit
import SwiftUI

/// Captures the `NSWindow` hosting a SwiftUI view so window-broadcast
/// notifications can be gated to the key window. `AppCommandDefinition`
/// posts menu commands to `NotificationCenter` with no window identity, and
/// every window's `ContentView` observes them; without this gate a second
/// window (restoration, the Dock's New Window) executes every command too —
/// ⌘W closing a tab in both windows, ⌘O presenting two modal open panels.
/// Mirrors the editor bridge's `isCommandTargetWindow`.
@MainActor
final class HostingWindowBox: ObservableObject {
    weak var window: NSWindow?

    /// Whether this view's window should act on a window-broadcast command.
    /// A nil window opens the gate: that is the headless test environment
    /// (views are exercised without windows) and the brief pre-attachment
    /// moment, neither of which can be a *background* window. A real
    /// background window has a window that is not key and is blocked; when
    /// no window is key at all the gate also opens, matching the editor
    /// bridge so a command isn't dropped in the gap between a window closing
    /// and the next becoming key.
    var isCommandTargetWindow: Bool {
        guard let window else { return true }
        return window.isKeyWindow || NSApp.keyWindow == nil
    }

    /// Whether `notification` was posted by an object living in this view's
    /// window. Used to filter per-editor status notifications (selection
    /// location/statistics), whose payloads carry the posting text view.
    func isFromHostedWindow(_ notification: Notification) -> Bool {
        guard let window else { return true }
        guard let view = notification.object as? NSView else { return true }
        return view.window === window
    }
}

/// Invisible view that records the hosting window into `box`.
struct HostingWindowReader: NSViewRepresentable {
    let box: HostingWindowBox

    func makeNSView(context: Context) -> HostingWindowReaderView {
        let view = HostingWindowReaderView()
        view.box = box
        return view
    }

    func updateNSView(_ nsView: HostingWindowReaderView, context: Context) {
        nsView.box = box
        nsView.box?.window = nsView.window
    }
}

final class HostingWindowReaderView: NSView {
    var box: HostingWindowBox?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        box?.window = window
    }
}

/// Monotonic token for `refreshWorkspaceFolder`: overlapping tree walks
/// publish last-STARTED, not last-finished. Reference-boxed (not @State)
/// because bumping it must not invalidate the view body.
@MainActor
final class WorkspaceFolderRefreshGeneration {
    var value: UInt64 = 0
}

/// Monotonic token for `checkForExternalFileChanges`: the byte read + decode +
/// compare runs off the main actor, so a later scene-active/focus scan
/// supersedes an in-flight older one's results instead of both writing warning
/// state. Reference-boxed (not @State) because bumping it must not invalidate
/// the view body.
@MainActor
final class ExternalChangeScanGeneration {
    var value: UInt64 = 0
}

/// Last autosave-failure fingerprint, deduping the repeated alert an
/// outstanding external change would otherwise present after every typing
/// pause. Reference-boxed: mutating it must not invalidate the view body.
@MainActor
final class AutoSaveAlertFingerprint {
    var value: String?
}
