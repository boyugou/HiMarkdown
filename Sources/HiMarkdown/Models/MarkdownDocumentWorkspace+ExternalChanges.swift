import Foundation

extension MarkdownDocumentWorkspace {
    enum ExternalFileApplication: Equatable {
        case discarded
        case unchanged
        case reloaded
        case warning(ExternalChangeWarning)
        case relocated(bookmark: Data, warning: ExternalChangeWarning?)
        case failure(String)
    }

    /// Compare the live tab's saved baseline with the probe's input. A later
    /// save, manual reload, encoding change, or move supersedes that disk read.
    mutating func applyExternalFileChange(
        _ outcome: ExternalChangeProbeOutcome,
        checked original: MarkdownDocument,
        protectingActiveEditor: Bool,
        isOpenElsewhere: (URL) -> Bool = { _ in false }
    ) -> ExternalFileApplication {
        guard let live = documents.first(where: { $0.sessionID == original.sessionID }),
              live.fileURL == original.fileURL,
              live.savedText.isLiterallyEqual(to: original.savedText),
              live.loadedFileModificationDate == original.loadedFileModificationDate,
              live.diskIdentity == original.diskIdentity,
              live.comparesExternalChangesByDate == original.comparesExternalChangesByDate,
              live.textEncoding == original.textEncoding, live.lineEnding == original.lineEnding else {
            return .discarded
        }

        let canReload = !live.isDirty && !live.isAutosavedUntitled
            && !(protectingActiveEditor && live.sessionID == activeDocumentID)
        switch outcome {
        case .unchanged:
            return .unchanged
        case .updatedIdentity(let identity):
            var updated = live
            updated.diskIdentity = identity
            replaceDocument(sessionID: live.sessionID, with: updated)
            return .unchanged
        case .failure(let message):
            return .failure(message)
        case .changed(let warning, let reload):
            guard canReload, var reload else {
                return .warning(warning)
            }
            // The worker may have read a different spelling of the same path
            // through its scoped bookmark. Retain the open tab's URL.
            reload.fileURL = live.fileURL
            replaceDocument(sessionID: live.sessionID, with: live.refreshed(fromDisk: reload))
            return .reloaded
        case .relocated(let relocation):
            let isTaken = documents.contains {
                $0.sessionID != live.sessionID && $0.fileURL?.isSameDocument(as: relocation.url) == true
            }
            guard !isTaken, !isOpenElsewhere(relocation.url) else {
                guard let oldURL = live.fileURL else { return .discarded }
                return .warning(ExternalChangeWarning(url: oldURL, fingerprint: .missing))
            }
            var relocated = live
            var warning = relocation.warning
            if canReload, let reload = relocation.reload {
                relocated = live.refreshed(fromDisk: reload)
                warning = nil
            }
            relocated.fileURL = relocation.url
            relocated.displayName = relocation.url.lastPathComponent
            replaceDocument(sessionID: live.sessionID, with: relocated)
            return .relocated(bookmark: relocation.bookmark, warning: warning)
        }
    }
}
