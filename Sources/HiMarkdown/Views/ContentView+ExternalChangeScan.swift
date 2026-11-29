import SwiftUI

extension ContentView {
    /// Scans every open tab for on-disk changes when the window becomes active.
    ///
    /// The byte read + decode + compare for each document runs off the main
    /// actor: bookmark resolution (main-actor state) produces a `Sendable`
    /// target per document, a detached task probes each with the exact same
    /// check the synchronous path uses (``ExternalChangeProbe``), and the
    /// results are applied back on the main actor. The alert-suppression and
    /// warning-state threading stay on-main in
    /// ``ExternalChangeWorkspaceScanner`` — only the disk work moved.
    ///
    /// Probes run sequentially in the detached task rather than in parallel: a
    /// window has few open tabs of small `.md` files, and the goal is to free
    /// the main actor (achieved by the single detached hop), not to shorten the
    /// off-main wall-clock nobody is blocked on. Sequential probing also keeps
    /// the scanner's stop-at-first-alert order trivially identical to the
    /// synchronous path.
    func checkForExternalFileChanges() {
        let documents = documentsStartingWithActiveTab()
        guard !documents.isEmpty else { return }
        let targets = documents.map { documentAccessService.resolvedExternalChangeTarget(for: $0) }
        externalChangeScanGeneration.value &+= 1
        let generation = externalChangeScanGeneration.value
        Task {
            let outcomes = await Task.detached(priority: .userInitiated) {
                targets.map { $0.map(ExternalChangeProbe.run) }
            }.value
            // A newer scan (another scene-active/focus) supersedes this one, so
            // an older in-flight result never clobbers fresher warning state.
            guard externalChangeScanGeneration.value == generation else { return }
            applyExternalChangeScan(documents: documents, outcomes: outcomes)
        }
    }

    /// Feeds off-main probe outcomes through the on-main scanner, reproducing
    /// the synchronous path's decision logic exactly: a `.changed` outcome reads
    /// as an external change (its precomputed warning used verbatim), a
    /// `.failure` rethrows the probe error so the scanner reports the same
    /// per-document failure, and everything else reads as unchanged. The
    /// scanner's `lastWarning` comparison and stop-at-first-alert short-circuit
    /// run here on-main against live warning state, unchanged.
    private func applyExternalChangeScan(
        documents: [MarkdownDocument],
        outcomes: [ExternalChangeProbeOutcome?]
    ) {
        var outcomeByID: [UUID: ExternalChangeProbeOutcome] = [:]
        for (document, outcome) in zip(documents, outcomes) {
            if let outcome { outcomeByID[document.sessionID] = outcome }
        }
        let controller = ExternalChangeController(
            hasExternalChanges: { document in
                switch outcomeByID[document.sessionID] {
                case .failure(let message):
                    throw ExternalChangeProbeError(message: message)
                case .changed:
                    return true
                case .unchanged, .none:
                    return false
                }
            },
            externalChangeWarning: { document in
                if case .changed(let warning) = outcomeByID[document.sessionID] {
                    return warning
                }
                return nil
            }
        )
        let scanner = ExternalChangeWorkspaceScanner(controller: controller)
        if let outcome = scanner.scan(documents: documents, warningState: &externalChangeWarningState) {
            workspace.setActive(id: outcome.document.sessionID)
            if let alert = outcome.alert {
                alertState.present(alert)
            } else if let error = outcome.error {
                alertState.present(controller.alertForFailedCheck(document: outcome.document, error: error))
            }
        }
    }

    private func documentsStartingWithActiveTab() -> [MarkdownDocument] {
        guard !workspace.documents.isEmpty else { return [] }
        let activeIndex = min(max(workspace.activeIndex, 0), workspace.documents.count - 1)
        return Array(workspace.documents[activeIndex...]) + Array(workspace.documents[..<activeIndex])
    }
}
