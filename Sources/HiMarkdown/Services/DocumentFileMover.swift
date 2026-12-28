import Foundation

/// Gives the file of an open document another name or folder.
///
/// The App Sandbox allows that where the person gave access: to everything in a
/// folder that was opened once, or to a single file that was. A single file may
/// be written but not get another name, because its folder belongs to nobody.
/// `needsConfirmation` tells this refusal apart, and the system's save panel can
/// then ask for the new place, which includes the permission.
@MainActor
struct DocumentFileMover {
    private let accessURLs: (URL) -> [URL]
    private let fileAccess: SecurityScopedFileAccess
    private let rememberAccess: (URL) -> Void
    private let moveFile: (URL, URL) throws -> Void

    init(
        accessURLs: @escaping (URL) -> [URL],
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        rememberAccess: @escaping (URL) -> Void,
        moveFile: @escaping (URL, URL) throws -> Void = { try WorkspaceFileMutation.move($0, to: $1) }
    ) {
        self.accessURLs = accessURLs
        self.fileAccess = fileAccess
        self.rememberAccess = rememberAccess
        self.moveFile = moveFile
    }

    /// `granted` comes from a panel, which gives access to it.
    func move(_ url: URL, to destination: URL, granting granted: [URL] = [], _ relocation: FileRelocation) throws {
        guard !relocation.isTaken(destination) else {
            throw WorkspaceFileMutation.MutationError.destinationExists(destination)
        }
        try fileAccess.withAccess(to: accessURLs(url) + granted) {
            try moveFile(url, destination)
            _ = relocation.finish([destination])
            // On another disk it is a new file, which the old permission does not open.
            rememberAccess(destination)
        }
    }

    static func needsConfirmation(_ error: Error) -> Bool {
        (error as? CocoaError)?.code == .fileWriteNoPermission
    }
}
