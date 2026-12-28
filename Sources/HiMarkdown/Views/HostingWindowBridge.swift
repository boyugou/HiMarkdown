import AppKit
import os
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
    private static let documentWindows = NSHashTable<NSWindow>.weakObjects()
    private let receivesExternalFiles: Bool
    weak var window: NSWindow? {
        didSet {
            guard receivesExternalFiles, oldValue !== window else { return }
            if let oldValue { Self.documentWindows.remove(oldValue) }
            if let window { Self.documentWindows.add(window) }
        }
    }

    init(receivesExternalFiles: Bool = false) {
        self.receivesExternalFiles = receivesExternalFiles
    }

    var isExternalOpenTarget: Bool {
        externalOpenTarget(key: NSApp?.keyWindow, ordered: NSApp?.orderedWindows.filter(\.isVisible) ?? [])
    }

    /// Utility windows can be key without being able to open a document.
    /// Choose one attached editor in that case, in AppKit's front-to-back order.
    func externalOpenTarget(key: NSWindow?, ordered: [NSWindow]) -> Bool {
        guard receivesExternalFiles, let window else { return false }
        if let key, Self.documentWindows.contains(key) { return window === key }
        return window === ordered.first(where: { Self.documentWindows.contains($0) })
    }

    /// Whether this view's window should act on a window-broadcast command.
    /// A nil window opens the gate: that is the headless test environment
    /// (views are exercised without windows) and the brief pre-attachment
    /// moment, neither of which can be a *background* window.
    var isCommandTargetWindow: Bool {
        guard let window else { return true }
        return Self.isCommandTarget(window)
    }

    /// The key window acts on a command. In the gap between a window closing
    /// and the next becoming key, the frontmost document window does, and no
    /// other: a command must never run in two windows.
    static func isCommandTarget(
        _ window: NSWindow, key: NSWindow? = NSApp?.keyWindow,
        ordered: [NSWindow] = NSApp?.orderedWindows.filter(\.isVisible) ?? []
    ) -> Bool {
        if let key { return window === key }
        let front = ordered.first { documentWindows.contains($0) }
        return front == nil || window === front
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

/// A newer probe supersedes an older result for the same open tab.
@MainActor
final class ExternalChangeScanGeneration {
    private var value: UInt64 = 0
    private nonisolated let latest = OSAllocatedUnfairLock(initialState: [UUID: UInt64]())
    private var deferred: Set<UUID> = []
    private var failures: [UUID: String] = [:]

    func begin(for sessions: [UUID], keeping openSessions: Set<UUID>) -> UInt64 {
        failures = failures.filter { openSessions.contains($0.key) }
        deferred.formIntersection(openSessions)
        value &+= 1
        let generation = value
        latest.withLock { stamps in
            stamps = stamps.filter { openSessions.contains($0.key) }
            for id in sessions { stamps[id] = generation }
        }
        return generation
    }

    nonisolated func isCurrent(_ generation: UInt64, for session: UUID) -> Bool {
        latest.withLock { $0[session] == generation }
    }

    func deferUntilSaved(_ session: UUID) {
        deferred.insert(session)
    }

    func takeDeferredScan(for session: UUID) -> Bool {
        deferred.remove(session) != nil
    }

    func recordFailure(_ message: String?, for session: UUID) -> Bool {
        let wasDifferent = failures[session] != message
        failures[session] = message
        return wasDifferent
    }

    func invalidate() {
        latest.withLock { $0.removeAll() }
        deferred.removeAll()
        failures.removeAll()
    }
}

/// Last autosave-failure fingerprint, deduping the repeated alert an
/// outstanding external change would otherwise present after every typing
/// pause. Reference-boxed: mutating it must not invalidate the view body.
@MainActor
final class AutoSaveAlertFingerprint {
    var value: String?
}
