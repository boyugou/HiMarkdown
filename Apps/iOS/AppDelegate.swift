import notify
import UIKit

/// UIKit application entry point. The app uses a UIKit lifecycle (rather than a
/// SwiftUI `App`) so the `WorkspaceSplitViewController` is the genuine window
/// root: hosting a `UISplitViewController` inside a SwiftUI `WindowGroup` left
/// its display mode resolving against the host's transient compact trait, so the
/// sidebar floated over the editor instead of tiling beside it.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UndoManager.zzWatch()
        // Seed the welcome document once, before any scene connects and restores
        // its last-opened file, so a first launch opens to it instead of an
        // empty store.
        WelcomeDocument.seedIfFirstLaunch(into: MyFilesStore.documentsRoot)
        // Mirror the chosen accent into the App Group so the share extension can
        // tint its sheet to match, even for an accent chosen before this shipped.
        EditorPreferenceStore.mirrorAccentToAppGroup()
        // A share can finish in another window while this app stays foreground.
        var token: Int32 = 0
        notify_register_dispatch(ShareInboxContainer.itemReadyNotification, &token, .main) { _ in
            MainActor.assumeIsolated {
                guard UIApplication.shared.applicationState == .active else { return }
                SceneDelegate.importPendingShares()
            }
        }
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}
