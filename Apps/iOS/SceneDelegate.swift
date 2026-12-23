import PlatformKit
import UIKit

/// Per-scene window setup. Each scene owns its own `WorkspaceSplitViewController`
/// (My Files browser + editor), so the iPad's two-documents-side-by-side
/// multitasking gives each window an independent open document. Open-in and
/// Handoff requests route into THIS scene's browser, never broadcast.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    private static let sceneDocumentActivityType = "com.himarkdown.sceneDocument"
    private static let sceneDocumentKey = "document"

    private var root: WorkspaceSplitViewController? {
        window?.rootViewController as? WorkspaceSplitViewController
    }

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.tintColor = MarkdownAccent.currentColor
        let workspace = WorkspaceSplitViewController()
        window.rootViewController = workspace
        self.window = window
        workspace.prepareVerificationDocument()
        window.makeKeyAndVisible()
        guard !WorkspaceSplitViewController.requestsVerificationLaunch else { return }

        // A document handed off, opened-in, or tapped in Spotlight at launch.
        if let context = connectionOptions.urlContexts.first {
            open(context.url, inPlace: context.options.openInPlace)
        } else if let activity = connectionOptions.userActivities.first {
            if let document = Self.document(in: activity) {
                // A row that was opened in a window of its own, or dragged to the edge.
                root?.openDocument(named: document)
            } else if let path = SpotlightIndexer.documentPath(from: activity),
                      FileManager.default.fileExists(atPath: path) {
                root?.openDocument(URL(fileURLWithPath: path))
            } else if let url = MarkdownHandoff.fileURL(from: activity) {
                open(url)
            }
        } else if let document = session.stateRestorationActivity.flatMap(Self.document(in:)) {
            // Restore THIS scene's own last document (multi-window: each window
            // resumes independently, rather than sharing a single global key).
            root?.openDocument(named: document)
        }
    }

    func stateRestorationActivity(for scene: UIScene) -> NSUserActivity? {
        root?.currentOpenDocumentURL.flatMap { Self.activity(for: $0) }
    }

    /// Asks a window to show `url`: the one that is restored, or a new one.
    static func activity(for url: URL, in locations: OutsideLocations = .shared) -> NSUserActivity? {
        guard let document = DocumentReference.string(for: url, in: locations) else { return nil }
        let activity = NSUserActivity(activityType: sceneDocumentActivityType)
        activity.title = url.deletingPathExtension().lastPathComponent
        activity.userInfo = [sceneDocumentKey: document]
        return activity
    }

    static func document(in activity: NSUserActivity) -> String? {
        guard activity.activityType == sceneDocumentActivityType else { return nil }
        return activity.userInfo?[sceneDocumentKey] as? String
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let context = URLContexts.first else { return }
        open(context.url, inPlace: context.options.openInPlace)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        // A Spotlight result reopens the stored document it points at.
        if let path = SpotlightIndexer.documentPath(from: userActivity),
           FileManager.default.fileExists(atPath: path) {
            root?.openDocument(URL(fileURLWithPath: path))
            return
        }
        // Prefer the continuation stream (transfers the document content, so it
        // works for a local file on another device); fall back to opening a
        // same-path file directly when the activity carries one that resolves
        // here.
        if userActivity.supportsContinuationStreams {
            // Capture the (Sendable) fallback URL up front so the @Sendable
            // completion doesn't retain the non-Sendable activity.
            let fallbackURL = MarkdownHandoff.fileURL(from: userActivity)
            userActivity.getContinuationStreams { [weak self] inputStream, _, _ in
                guard let inputStream else {
                    if let fallbackURL { DispatchQueue.main.async { self?.open(fallbackURL) } }
                    return
                }
                let box = HandoffStreamBox(stream: inputStream)
                DispatchQueue.global(qos: .userInitiated).async {
                    let data = MarkdownHandoffStream.receiveAll(from: box.stream)
                    guard let payload = MarkdownHandoffPayload.decode(data) else { return }
                    DispatchQueue.main.async { self?.root?.receiveHandoff(payload) }
                }
            }
        } else if let url = MarkdownHandoff.fileURL(from: userActivity) {
            open(url)
        }
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        // Refresh the system-search index each time the app comes forward
        // (including launch), so renames, moves, and deletes are reflected. A
        // full rebuild is self-correcting and cheap for a personal store.
        SpotlightIndexer.reindex(root: MyFilesStore.documentsRoot)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        Self.importPendingShares()
        // Headless visual-QA seam (no-op without a HIMARKDOWN_* flag): present a
        // settings/statistics sheet for a Simulator screenshot once the scene has
        // settled, independent of whether a document finished loading.
        if ProcessInfo.processInfo.environment["HIMARKDOWN_PRESENT_SETTINGS"] != nil
            || ProcessInfo.processInfo.environment["HIMARKDOWN_PRESENT_STATISTICS"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.root?.presentVerificationSheetIfRequested()
            }
        }
    }

    static func importPendingShares() {
        Task {
            let arrived = await ShareInboxImporter.shared.importPendingIntoMyFiles()
            guard !arrived.isEmpty else { return }
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                (scene.delegate as? SceneDelegate)?.root?.rootBrowser.markNewlyArrived(arrived)
            }
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        // The window is being torn down: flush and close the open document
        // explicitly (the editor's per-appearance teardown can't see a scene
        // disconnect). onSourceChange already persisted edits per keystroke; this
        // runs the final coordinated save.
        root?.closeCurrentDocument()
    }

    /// A document from the Files app or another app. One that may be edited where it
    /// is stays there; a copy handed over for this app joins My Files.
    private func open(_ url: URL, inPlace: Bool = true) {
        root?.rootBrowser.openExternalURL(url, inPlace: inPlace)
    }
}
