import Foundation

struct UntitledDocumentAutosaveDestination {
    private let autosaveDirectory: () throws -> URL
    private let fileName: (UUID) -> String
    private let fileManager: FileManager
    private let fileAccess: SecurityScopedFileAccess

    /// - Parameter autosaveDirectory: Produces the folder new untitled documents
    ///   are created in. Defaults to the app-managed Application Support folder.
    ///   Inject a `NewFileDefaultFolderResolver.directory` to honor a
    ///   user-chosen default folder; the directory's security scope is held
    ///   around the create filesystem call via `fileAccess`, so a folder
    ///   outside the sandbox container stays writable.
    /// - Parameter fileName: Maps a document's session ID to its autosave file
    ///   name. Defaults to a session-derived name so every autosave tick of the
    ///   same untitled document resolves to the SAME path.
    init(
        autosaveDirectory: @escaping () throws -> URL = Self.defaultAutosaveDirectory,
        fileName: @escaping (UUID) -> String = Self.defaultFileName,
        fileManager: FileManager = .default,
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess()
    ) {
        self.autosaveDirectory = autosaveDirectory
        self.fileName = fileName
        self.fileManager = fileManager
        self.fileAccess = fileAccess
    }

    /// The autosave destination for the untitled document with `sessionID`.
    ///
    /// The path is derived DETERMINISTICALLY from `sessionID`, so repeated
    /// autosaves of one untitled document always target the same file. That is
    /// what lets the write claim a stable `fileURL` even when a given write's
    /// completion is rejected (its snapshot went stale against live text the
    /// user kept typing) — without a session-stable path each tick would probe
    /// for a fresh name and orphan the previous file. The name stays
    /// human-readable (the document's tab still shows "Untitled"; this is only
    /// the on-disk backing file inside the autosave folder).
    func url(forSessionID sessionID: UUID) throws -> URL {
        let directory = try autosaveDirectory()
        return try fileAccess.withAccess(to: directory) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory.appendingPathComponent(fileName(sessionID))
        }
    }

    static func isDefaultAutosaveURL(_ url: URL) -> Bool {
        guard let directory = try? defaultAutosaveDirectory() else {
            return false
        }

        let directoryPath = directory.standardizedFileURL.path
        let filePath = url.standardizedFileURL.path
        return filePath.hasPrefix(directoryPath + "/")
    }

    static func defaultAutosaveDirectory() throws -> URL {
        let supportDirectory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return supportDirectory
            .appendingPathComponent("Hi Markdown", isDirectory: true)
            .appendingPathComponent("Autosaved Untitled Documents", isDirectory: true)
    }

    /// A stable, human-readable file name for the untitled document `sessionID`.
    /// The short session prefix keeps two concurrently-open untitled documents
    /// from colliding on one file while staying deterministic across ticks.
    private static func defaultFileName(for sessionID: UUID) -> String {
        let shortID = sessionID.uuidString.prefix(8)
        return "Untitled \(shortID).md"
    }
}
