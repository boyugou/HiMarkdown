import AppKit
import SwiftUI

@main
struct HiMarkdownApp: App {
    static let documentWindowGroup = "document"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @AppStorage(EditorPreferences.restoreLastDocumentKey)
    private var restoresLastSession = EditorPreferences.defaultRestoreLastDocument

    var body: some Scene {
        // The system keeps the identity of each window and gives it back at the
        // next launch if its setting for restoring windows allows that. The
        // window finds its documents with it; see `WindowSessionStore`.
        WindowGroup(id: Self.documentWindowGroup, for: UUID.self) { $windowID in
            if MarkdownExportVerificationLaunch.isRequested {
                // Verification launch: run the export and exit without spinning up
                // the editor scene, whose concurrent teardown otherwise traps at
                // the abrupt exit. See `MarkdownExportVerificationLaunch`.
                Color.clear
            } else {
                ContentView(windowID: $windowID)
                    .frame(minWidth: SideColumns.minimumWindowWidth, minHeight: 400)
            }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 960, height: 720)
        .restorationBehavior(restoresLastSession ? .automatic : .disabled)
        .commands {
            HiMarkdownCommands()
        }

        Settings {
            SettingsView()
        }

        Window(L("Acknowledgements"), id: "acknowledgements") {
            AcknowledgementsView()
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let windowsForTermination: @MainActor () -> [NSWindow]
    private let activateApplication: @MainActor () -> Void
    // Internal (not private) so the Handoff extension in its own file can route
    // a received document through the same external-open queue.
    let pendingExternalOpenURLs: PendingExternalOpenURLs
    let documentWindows: DocumentWindows
    private let diagnostics: AppDiagnostics
    private var editorKeyMonitor: Any?
    private var isDeferringTermination = false
    // NSApplication.servicesProvider does not retain its target.
    private var servicesProvider: ServicesProvider?

    override init() {
        windowsForTermination = { NSApp.windows }
        activateApplication = {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
        pendingExternalOpenURLs = .shared
        documentWindows = .shared
        diagnostics = AppDiagnostics()
        super.init()
    }

    init(
        windowsForTermination: @escaping @MainActor () -> [NSWindow] = { NSApp.windows },
        activateApplication: @escaping @MainActor () -> Void = {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        },
        pendingExternalOpenURLs: PendingExternalOpenURLs = .shared,
        documentWindows: DocumentWindows = DocumentWindows(),
        diagnostics: AppDiagnostics = AppDiagnostics()
    ) {
        self.windowsForTermination = windowsForTermination
        self.activateApplication = activateApplication
        self.pendingExternalOpenURLs = pendingExternalOpenURLs
        self.documentWindows = documentWindows
        self.diagnostics = diagnostics
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if MarkdownExportVerificationLaunch.isRequested {
            MarkdownExportVerificationLaunch.run()
            return
        }
        // Suppress the system "Tabs" menu and window-tabbing UI — a single
        // document per window is the model, so window tabs add no value.
        NSWindow.allowsAutomaticWindowTabbing = false
        activateApplication()
        let servicesProvider = ServicesProvider()
        self.servicesProvider = servicesProvider
        NSApp.servicesProvider = servicesProvider
        AppAppearanceMode.applyStored()
        installEditorKeyMonitor()
        diagnostics.record(.launched)
    }

    /// Toggles Source Code Mode on ⌘/ via an app-level key monitor.
    ///
    /// SwiftUI's `Commands` renders the ⌘/ accelerator but never fires it on
    /// current macOS (other shortcuts on the same `Toggle` mechanism, e.g. ⇧⌘L,
    /// do work — `/` specifically is dropped), and `performKeyEquivalent` does
    /// not reach the editor view in source mode. A local monitor catches the
    /// event before responder dispatch, in every mode, and writes the
    /// preference's `@AppStorage`-backed UserDefaults value so the editor
    /// re-renders symmetrically.
    private func installEditorKeyMonitor() {
        editorKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            Self.routeEditorKey($0)
        }
    }

    static func routeEditorKey(_ event: NSEvent) -> NSEvent? {
        // Mask to the four real modifiers so a `/` that arrives with a
        // keypad/function flag (the `/` key reports `.numericPad` on some
        // keyboards) still matches — a strict `== .command` check drops it.
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if modifiers == .command, event.charactersIgnoringModifiers == "/" {
            let key = EditorPreferences.sourceCodeModeKey
            UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: key), forKey: key)
            return nil
        }
        // A shortcut such as Paste or Select All can go straight to a
        // menu command without the text view receiving keyDown.
        if !modifiers.isEmpty, let view = event.window?.firstResponder as? MarkdownTextView,
           view.pendingTableCellOpen != nil, view.openPendingTableCell() == nil,
           view.window?.firstResponder === view {
            // Keep document commands (Save, Close) available without
            // letting a failed handoff edit a stale selection.
            view.window?.makeFirstResponder(nil)
        }
        // Resolve the actual responder after a pending cell handoff.
        // The SwiftUI menu can still describe the previous selection.
        if modifiers == .command,
           event.charactersIgnoringModifiers == "\r" || event.charactersIgnoringModifiers == "\u{3}",
           event.window?.insertRowBelowInFocusedTable() == true {
            return nil
        }
        return event
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        // Every supported file opens in its own tab: selecting several files
        // in Finder and choosing Open With must not drop all but the first.
        let supported = urls.filter(MarkdownFileDropResolver.isSupportedFileURL)
        guard !supported.isEmpty else { return }

        diagnostics.record(.openedExternalDocument)
        openExternally(supported)
    }

    func openExternally(_ urls: [URL]) {
        pendingExternalOpenURLs.submit(urls)
        documentWindows.openWindowForWaitingContent()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        EditorPreferences.quitWhenLastWindowClosed()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isDeferringTermination else { return .terminateLater }
        let reply = WindowCloseGuardDelegate.requestApplicationClose(windowsForTermination()) { allowed in
            self.isDeferringTermination = false
            self.recordTerminationDecision(allowed)
            sender.reply(toApplicationShouldTerminate: allowed)
        }
        isDeferringTermination = reply == .terminateLater
        if !isDeferringTermination { recordTerminationDecision(reply == .terminateNow) }
        return reply
    }

    private func recordTerminationDecision(_ allowed: Bool) {
        if allowed { documentWindows.finishSessions() }
        diagnostics.record(allowed ? .terminationAllowed : .terminationCancelledForUnsavedWindow)
    }
}
