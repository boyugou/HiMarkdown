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

/// A newly confirmed location and its security-scoped grant. A move can
/// also carry a changed disk version, which still needs conflict handling.
struct ExternalFileRelocation: Sendable, Equatable {
    let url: URL
    let bookmark: Data
    let warning: ExternalChangeWarning?
    let reload: MarkdownDocument?
}

/// The worker returns a complete reload candidate so the main actor can
/// decide whether it is safe to install without re-reading the file.
enum ExternalChangeProbeOutcome: Sendable, Equatable {
    case unchanged
    case changed(warning: ExternalChangeWarning, reload: MarkdownDocument?)
    case relocated(ExternalFileRelocation)
    case failure(message: String)
}

enum ExternalChangeProbe {
    nonisolated static func run(_ target: ResolvedExternalChangeTarget) -> ExternalChangeProbeOutcome {
        let files = MarkdownFileService()
        let accessURL = target.documentToCheck.fileURL ?? target.originalURL
        let originalPath = target.originalURL.canonicalDocumentPath
        let resolvedPath = accessURL.canonicalDocumentPath
        let missing = ExternalChangeWarning(url: target.originalURL, fingerprint: .missing)

        do {
            if resolvedPath != originalPath {
                let relocation = try confirmedSameFolderRename(target, originalPath: originalPath,
                                                               resolvedPath: resolvedPath, scopedURL: accessURL)
                return relocation.map(ExternalChangeProbeOutcome.relocated)
                    ?? .changed(warning: missing, reload: nil)
            }
            guard let (fingerprint, loaded) = try files.externalDiskChange(for: target.documentToCheck) else {
                return .unchanged
            }
            if let url = loaded?.fileURL, url.canonicalDocumentPath != originalPath {
                return .changed(warning: missing, reload: nil)
            }
            return .changed(warning: ExternalChangeWarning(url: target.originalURL, fingerprint: fingerprint), reload: loaded)
        } catch {
            return .failure(message: error.localizedDescription)
        }
    }

    private nonisolated static func confirmedSameFolderRename(
        _ target: ResolvedExternalChangeTarget, originalPath: URL, resolvedPath: URL, scopedURL: URL
    ) throws -> ExternalFileRelocation? {
        guard resolvedPath.deletingLastPathComponent() == originalPath.deletingLastPathComponent(),
              WorkspaceFolderTree.markdownExtensions.contains(resolvedPath.pathExtension.lowercased()),
              !resolvedPath.isInsideTrashFolder else { return nil }
        return try SecurityScopedFileAccess().withAccess(to: scopedURL) {
            let fileManager = FileManager.default
            guard (try? scopedURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  !fileManager.fileExists(atPath: originalPath.path)
                    || WorkspaceFileMutation.isSameFile(originalPath, resolvedPath),
                  let bookmark = try? scopedURL.bookmarkData(options: [.withSecurityScope],
                                                             includingResourceValuesForKeys: nil, relativeTo: nil) else {
                return nil
            }

            let change = try MarkdownFileService().externalDiskChange(for: target.documentToCheck)
            if change?.0 == .missing { return nil }
            return ExternalFileRelocation(url: scopedURL, bookmark: bookmark,
                                          warning: change.map { ExternalChangeWarning(url: scopedURL, fingerprint: $0.0) },
                                          reload: change?.1)
        }
    }
}
