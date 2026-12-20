import Foundation

/// The bookmark-resolved URL supplies access for the disk read. Keep the
/// originally opened URL for warnings and for verifying external moves.
struct ResolvedExternalChangeTarget: Sendable {
    let sessionID: UUID
    let originalURL: URL
    let documentToCheck: MarkdownDocument
    let workspaceAccessURL: URL?

    init(sessionID: UUID, originalURL: URL, documentToCheck: MarkdownDocument, workspaceAccessURL: URL? = nil) {
        self.sessionID = sessionID
        self.originalURL = originalURL
        self.documentToCheck = documentToCheck
        self.workspaceAccessURL = workspaceAccessURL
    }
}

/// A newly confirmed location and its security-scoped grant. A move can
/// also carry a changed disk version, which still needs conflict handling.
struct ExternalFileRelocation: Sendable, Equatable {
    let url: URL
    let bookmark: Data
    let warning: ExternalChangeWarning?
    let reload: MarkdownDocument?
    let workspaceAccessURL: URL?
}

/// The worker returns a complete reload candidate so the main actor can
/// decide whether it is safe to install without re-reading the file.
enum ExternalChangeProbeOutcome: Sendable, Equatable {
    case unchanged
    case updatedIdentity(DocumentDiskIdentity?)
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
                let relocation = try confirmedSameFolderRename(
                    target,
                    originalPath: originalPath,
                    resolvedPath: resolvedPath,
                    scopedURL: accessURL
                )
                return relocation.map(ExternalChangeProbeOutcome.relocated)
                    ?? .changed(warning: missing, reload: nil)
            }
            switch try files.observeExternalDisk(for: target.documentToCheck) {
            case .unchanged(let identity):
                if identity != target.documentToCheck.diskIdentity { return .updatedIdentity(identity) }
                return .unchanged
            case .changed(let fingerprint, let loaded):
                if !fingerprint.exists,
                   let relocation = try findWorkspaceRename(target, originalPath: originalPath) {
                    return .relocated(relocation)
                }
                if let url = loaded?.fileURL, url.canonicalDocumentPath != originalPath {
                    return .changed(warning: missing, reload: nil)
                }
                return .changed(
                    warning: ExternalChangeWarning(url: target.originalURL, fingerprint: fingerprint),
                    reload: loaded
                )
            }
        } catch {
            return .failure(message: error.localizedDescription)
        }
    }

    /// Some scoped bookmarks still resolve to the old path after a rename.
    /// Search its immediate directory only under the open workspace's scope,
    /// and require exactly one regular Markdown file with the old disk identity.
    private nonisolated static func findWorkspaceRename(
        _ target: ResolvedExternalChangeTarget, originalPath: URL
    ) throws -> ExternalFileRelocation? {
        guard let scope = target.workspaceAccessURL, let identity = target.documentToCheck.diskIdentity,
              identity.linkCount == 1,
              originalPath.pathComponents.starts(with: scope.canonicalDocumentPath.pathComponents) else { return nil }
        let parent = originalPath.deletingLastPathComponent()
        return try SecurityScopedFileAccess().withAccess(to: scope) {
            guard let siblings = try? FileManager.default.contentsOfDirectory(
                at: parent, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ) else { return nil }
            var match: URL?
            for url in siblings where url != originalPath && isMarkdownFileURL(url) {
                guard DocumentDiskIdentity.read(at: url) == identity else { continue }
                guard match == nil else { return nil }
                match = url
            }
            guard let match else { return nil }
            return try confirmedSameFolderRename(
                target, originalPath: originalPath, resolvedPath: match.canonicalDocumentPath,
                scopedURL: match, workspaceAccessURL: scope
            )
        }
    }

    private nonisolated static func confirmedSameFolderRename(
        _ target: ResolvedExternalChangeTarget, originalPath: URL, resolvedPath: URL, scopedURL: URL,
        workspaceAccessURL: URL? = nil
    ) throws -> ExternalFileRelocation? {
        guard resolvedPath.deletingLastPathComponent() == originalPath.deletingLastPathComponent(),
              isMarkdownFileURL(resolvedPath),
              !resolvedPath.isInsideTrashFolder,
              (target.documentToCheck.diskIdentity?.linkCount ?? 1) == 1 else { return nil }
        return try SecurityScopedFileAccess().withAccess(to: scopedURL) {
            let fileManager = FileManager.default
            guard (try? scopedURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  !fileManager.fileExists(atPath: originalPath.path)
                  || WorkspaceFileMutation.isSameFile(originalPath, resolvedPath),
                  let bookmark = try? scopedURL.bookmarkData(
                      options: [.withSecurityScope],
                      includingResourceValuesForKeys: nil,
                      relativeTo: nil
                  )
            else {
                return nil
            }

            var moved = target.documentToCheck
            moved.fileURL = scopedURL
            switch try MarkdownFileService().observeExternalDisk(for: moved, requiring: moved.diskIdentity) {
            case .unchanged:
                return ExternalFileRelocation(
                    url: scopedURL,
                    bookmark: bookmark,
                    warning: nil,
                    reload: nil,
                    workspaceAccessURL: workspaceAccessURL
                )
            case .changed(let fingerprint, let reload):
                guard fingerprint.exists else { return nil }
                return ExternalFileRelocation(
                    url: scopedURL,
                    bookmark: bookmark,
                    warning: ExternalChangeWarning(url: scopedURL, fingerprint: fingerprint),
                    reload: reload,
                    workspaceAccessURL: workspaceAccessURL
                )
            }
        }
    }

    private nonisolated static func isMarkdownFileURL(_ url: URL) -> Bool {
        WorkspaceFolderTree.markdownExtensions.contains(url.pathExtension.lowercased())
    }
}
