import EditorKit
import SwiftUI
import UIKit

/// Headless visual-QA seams: present the reader-settings and document-statistics
/// sheets on demand so a Simulator screenshot can capture them, without needing
/// to drive the editor's nav bar through injected touch events. Gated entirely
/// behind `HIMARKDOWN_*` launch-environment flags, so they never run in a real
/// session. The sheets are presented from the split controller (a valid
/// presenting context regardless of whether a document finished loading), using
/// the same `.formSheet` + `[.medium(), .large()]` detent configuration as the
/// editor's own `presentSettings` / `presentStatistics`, so the capture reflects
/// the production presentation.
extension WorkspaceSplitViewController {
    static var requestsVerificationLaunch: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["HIMARKDOWN_OPEN_SAMPLE"] != nil || env["HIMARKDOWN_OPEN_BROWSER"] != nil
            || env["HIMARKDOWN_SEED_DEMO"] != nil || env["HIMARKDOWN_SAMPLE_FOLDER"] != nil
    }

    /// Seed before the scene becomes visible. Restoring an old UIDocument and
    /// then replacing its file can let its coordinated close overwrite the
    /// fixture. Each launch owns a fresh URL and bypasses scene restoration.
    func prepareVerificationDocument() {
        let env = ProcessInfo.processInfo.environment
        if env["HIMARKDOWN_ISOLATED_STORE"] == "1", let folder = env["HIMARKDOWN_SAMPLE_FOLDER"] {
            if env["HIMARKDOWN_HIDE_KEYBOARD"] == "1" {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(hideOnScreenKeyboard(_:)),
                    name: UITextView.textDidBeginEditingNotification, object: nil
                )
            }
            if env["HIMARKDOWN_DARK"] == "1" {
                // The window takes this controller after the current turn.
                DispatchQueue.main.async { self.view.window?.overrideUserInterfaceStyle = .dark }
            }
            openDocumentFromSampleFolder(folder, named: env["HIMARKDOWN_SAMPLE_FILE"])
        }
        guard env["HIMARKDOWN_OPEN_SAMPLE"] != nil else { return }
        if env["HIMARKDOWN_ISOLATED_STORE"] == "1", let clipboard = env["HIMARKDOWN_SAMPLE_CLIPBOARD"] {
            UIPasteboard.general.string = clipboard
        }
        do {
            let content: Data
            if let path = env["HIMARKDOWN_SAMPLE_FILE"] {
                content = try Data(contentsOf: URL(fileURLWithPath: path))
            } else {
                content = Data("# Hi Markdown\n\nSample document.\n".utf8)
            }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString,
                isDirectory: true
            )
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("Sample.md")
            try content.write(to: url)
            openDocument(url)
        } catch {
            assertionFailure("Cannot prepare verification document: \(error)")
        }
    }

    /// Shows the app as it looks with a hardware keyboard, which a simulator
    /// does not have by itself.
    @objc private func hideOnScreenKeyboard(_ notification: Notification) {
        guard let view = notification.object as? UITextView, view.inputView == nil else { return }
        view.inputView = UIView()
        view.inputAccessoryView = nil
        view.reloadInputViews()
        // The keyboard had already moved the document.
        guard let document = view.superview as? UIScrollView else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            document.setContentOffset(CGPoint(x: 0, y: -document.adjustedContentInset.top), animated: false)
        }
    }

    /// Fills the isolated My Files store with a folder of documents and opens one
    /// of them the way a tap in the list does, without raising the keyboard.
    private func openDocumentFromSampleFolder(_ folder: String, named name: String?) {
        let source = URL(fileURLWithPath: folder, isDirectory: true)
        let store = MyFilesStore.documentsRoot
        do {
            let files = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
            for (age, file) in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }).enumerated() {
                var copy = store.appendingPathComponent(file.lastPathComponent)
                try FileManager.default.copyItem(at: file, to: copy)
                var values = URLResourceValues()
                values.contentModificationDate = Date(timeIntervalSinceNow: -86_400 * Double(1 + 3 * age))
                try copy.setResourceValues(values)
            }
            if let name { openDocument(store.appendingPathComponent(name)) }
        } catch {
            assertionFailure("Cannot prepare the sample folder: \(error)")
        }
    }

    /// Presents whichever verification sheet the launch environment requests.
    /// A no-op when neither flag is set. Call once the scene is active so the
    /// presentation lands on-screen.
    func presentVerificationSheetIfRequested() {
        let env = ProcessInfo.processInfo.environment
        if env["HIMARKDOWN_PRESENT_SETTINGS"] != nil {
            presentVerificationSettingsSheet()
        } else if env["HIMARKDOWN_PRESENT_STATISTICS"] != nil {
            presentVerificationStatisticsSheet()
        }
    }

    private func presentVerificationSettingsSheet() {
        let view = MarkdownSettingsView(onApply: {}, onDone: { [weak self] in self?.dismiss(animated: true) })
        presentFormSheet(UIHostingController(rootView: view))
    }

    private func presentVerificationStatisticsSheet() {
        let source = currentOpenDocumentURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            ?? "# Sample\n\nA few words of body text for the statistics view to count.\n"
        let stats = DocumentStatistics.compute(for: source)
        let view = DocumentStatisticsView(statistics: stats) { [weak self] in self?.dismiss(animated: true) }
        presentFormSheet(UIHostingController(rootView: view))
    }

    private func presentFormSheet(_ host: UIViewController) {
        host.modalPresentationStyle = .formSheet
        host.overrideUserInterfaceStyle = EditorPreferenceStore.selectedThemeInterfaceStyle
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        (presentedViewController ?? self).present(host, animated: true)
    }
}
