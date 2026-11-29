import Foundation

/// The main-actor-resolved inputs for one document's off-main external-change
/// probe.
///
/// Bookmark resolution touches the bookmark store, so it happens on the main
/// actor (via ``DocumentAccessService/resolvedExternalChangeTarget(for:)``) to
/// produce `documentToCheck` — a copy of the open document whose `fileURL` is
/// the security-scoped, bookmark-resolved URL the disk read holds scope on.
/// `originalURL` is the document's own file URL, reported back in the warning so
/// the alert names the file the user knows rather than a resolved container
/// path. All fields are value types, so the target is `Sendable` and crosses to
/// the off-main probe without a data race.
struct ResolvedExternalChangeTarget: Sendable {
    let sessionID: UUID
    let originalURL: URL
    let documentToCheck: MarkdownDocument
}

/// One document's off-main external-change probe result, carrying only the two
/// disk-derived facts the on-main decision logic needs: whether the file
/// changed and, when it did, the fingerprint-backed warning.
///
/// `failure` carries the check error's localized text rather than the error
/// itself: an arbitrary `Error` is not `Sendable` and cannot cross the actor
/// boundary, and the "could not check …" alert only ever renders
/// `localizedDescription`.
enum ExternalChangeProbeOutcome: Sendable, Equatable {
    case unchanged
    case changed(ExternalChangeWarning?)
    case failure(message: String)
}

/// A probe failure surfaced back on the main actor. `errorDescription` is the
/// original check error's `localizedDescription`, so the "could not check …"
/// alert reads identically to the synchronous path.
struct ExternalChangeProbeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Runs the byte-read + decode + compare external-change check off the main
/// actor.
///
/// This is the exact check `DocumentAccessService.hasExternalChanges` /
/// `externalChangeWarning` perform today — reproduced here so the disk work runs
/// off-main, while the decision and warning-state logic stay on-main in
/// ``ExternalChangeController`` and ``ExternalChangeWorkspaceScanner``. Nothing
/// about *what* is checked changes: it constructs a default ``MarkdownFileService``
/// and ``SecurityScopedFileAccess`` (matching a default-constructed
/// ``DocumentAccessService``), and reads the fingerprint only after the content
/// check reports a change, matching the on-main call order.
///
/// `nonisolated` and self-contained (captures no non-`Sendable` state), so it
/// runs inside a detached task. Security-scoped access is process-wide, not
/// thread-bound, so acquiring it here off-main is correct — the same property
/// ``WorkspaceFolderService/readContents(accessURL:files:maxBytes:maxFiles:maxTotalBytes:)``
/// relies on.
enum ExternalChangeProbe {
    nonisolated static func run(_ target: ResolvedExternalChangeTarget) -> ExternalChangeProbeOutcome {
        let fileAccess = SecurityScopedFileAccess()
        let fileService = MarkdownFileService()
        let accessURL = target.documentToCheck.fileURL ?? target.originalURL
        do {
            let hasChanges = try fileAccess.withAccess(to: accessURL) {
                try fileService.hasExternalChanges(for: target.documentToCheck)
            }
            guard hasChanges else { return .unchanged }
            let fingerprint = try fileAccess.withAccess(to: accessURL) {
                try fileService.externalFileFingerprint(for: target.documentToCheck)
            }
            return .changed(fingerprint.map {
                ExternalChangeWarning(url: target.originalURL, fingerprint: $0)
            })
        } catch {
            return .failure(message: error.localizedDescription)
        }
    }
}
