import MarkdownCore
import UIKit

/// When the text goes into the file, and what happens when that fails. `UIDocument` alone
/// writes fifteen seconds after the last keystroke, and never while someone keeps typing.
extension EditorViewController {
    /// How long the text rests before it is written, and how long it waits at most.
    static let savingDelay = Duration.seconds(2)
    static let longestSavingDelay = Duration.seconds(10)

    func saveSoon() {
        let now = ContinuousClock.now
        let first = firstUnsavedChange ?? now
        firstUnsavedChange = first
        savingDelay?.cancel()
        let wait = min(Self.savingDelay, first + Self.longestSavingDelay - now)
        savingDelay = Task { [weak self] in
            if wait > .zero { try? await Task.sleep(for: wait) }
            guard !Task.isCancelled, let self, isDocumentReady else { return }
            if await !saveNow() { reportFailedSave() }
        }
    }

    func reportFailedSave() {
        if document.hasForeignContents { askAboutVersionsIfNeeded() } else { presentSaveFailure() }
    }

    /// Writes the text and says whether it is in the file. What someone else wrote there
    /// meanwhile is taken in first. If it touches the same lines, nothing is written.
    func saveNow() async -> Bool {
        savingDelay?.cancel()
        firstUnsavedChange = nil
        for _ in 0..<3 {
            let takenIn = document.takenIn
            let isSaved = await withCheckedContinuation { done in
                document.autosave { done.resume(returning: $0) }
            }
            if isSaved {
                hasReportedSaveFailure = false
                return true
            }
            document.settleForeignContents()
            guard document.takenIn != takenIn, !document.hasForeignContents else { return false }
        }
        return false
    }

    /// For the moments when nobody can be asked: the document closes, or the app goes to
    /// the background and may be ended there. The other text gets a document of its own.
    func saveKeepingEveryVersion() async -> Bool {
        if await saveNow() { return true }
        guard document.hasForeignContents, let versions = await document.otherVersions() else { return false }
        do {
            try await settle(.both, versions.filter { $0.storage == nil })
            return true
        } catch {
            return false
        }
    }

    @objc func appDidEnterBackground() {
        guard isDocumentReady, document.hasUnsavedChanges else { return }
        let time = UIApplication.shared.beginBackgroundTask()
        Task {
            if await saveKeepingEveryVersion() { versionQuestion?.dismiss(animated: false) }
            UIApplication.shared.endBackgroundTask(time)
        }
    }

    @objc func appWillEnterForeground() {
        guard isDocumentReady else { return }
        document.lookForChanges()
        if document.hasUnsavedChanges { saveSoon() }
    }

    /// Shows the text after someone else changed the file. Only the lines that differ are
    /// replaced, so the caret and the page stay where they are, and Undo still works.
    func takeIn(_ text: String) {
        guard isDocumentReady else { return }
        if let change = TextMerge.replacement(from: controller.source, to: text) {
            let selection = controller.textView.selectedRange
            let length = (change.text as NSString).length
            var caret = selection.location
            if caret >= NSMaxRange(change.range) {
                caret += length - change.range.length
            } else if caret > change.range.location {
                caret = min(caret, change.range.location + length)
            }
            controller.apply(
                replacementRange: change.range, replacementString: change.text,
                selectedAfter: NSRange(location: caret, length: caret == selection.location ? selection.length : 0)
            )
        }
        if document.hasUnsavedChanges { saveSoon() }
    }

    /// Says it once. Every further attempt would only repeat it while the person types.
    func presentSaveFailure() {
        guard !hasReportedSaveFailure, presentedViewController == nil, viewIfLoaded?.window != nil else { return }
        hasReportedSaveFailure = true
        let alert = UIAlertController(
            title: NSLocalizedString("Couldn't save the document", comment: ""),
            message: NSLocalizedString(
                "Your latest edits may not be persisted. Check iCloud or device storage.",
                comment: ""
            ),
            preferredStyle: .alert
        )
        if document.fileURL.path(inside: MyFilesStore.documentsRoot) == nil {
            alert.addAction(UIAlertAction(title: NSLocalizedString("Copy to My Files", comment: ""), style: .default) {
                [weak self] _ in self?.rescueText()
            })
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }

    private func rescueText() {
        controller.commitPendingInput()
        let name = document.fileURL.deletingPathExtension().lastPathComponent
        let alert: UIAlertController
        do {
            let copy = try MyFilesStore().createFile(
                Data(document.source.utf8), named: name, extension: "md", in: MyFilesStore.documentsRoot
            )
            alert = UIAlertController(
                title: String(
                    format: NSLocalizedString("The copy is in My Files as \u{201C}%@\u{201D}", comment: ""),
                    copy.lastPathComponent
                ),
                message: nil, preferredStyle: .alert
            )
        } catch {
            alert = UIAlertController(
                title: NSLocalizedString("Couldn't save the document", comment: ""),
                message: error.localizedDescription, preferredStyle: .alert
            )
        }
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }
}
