import Foundation

/// Security-scoped write access with the untitled-in-default-folder bookmark
/// fallback. Both the main-actor `DocumentAccessService` (manual save) and the
/// background autosave writer (`BackgroundAutoSaveWriter`) run their disk writes
/// through this one type, so the sandbox access logic has a single home.
///
/// `@unchecked Sendable`: the stored members are a value-type file-access wrapper
/// and two closures over thread-safe Foundation APIs — security-scoped access
/// (`startAccessingSecurityScopedResource`), `NSFileCoordinator`, `FileManager`,
/// and a `UserDefaults`-backed bookmark store, all safe to call off the main
/// thread. The type holds no mutable state of its own, and
/// `AutoSaveScheduler` additionally confines every background call to a single
/// serial IO queue, so two writes never run concurrently.
struct SecurityScopedSaveAccess: @unchecked Sendable {
    private let fileAccess: SecurityScopedFileAccess
    private let resolveBookmark: (URL) throws -> ResolvedSecurityScopedBookmark
    private let forgetBookmark: (URL) -> Void

    init(
        fileAccess: SecurityScopedFileAccess,
        resolveBookmark: @escaping (URL) throws -> ResolvedSecurityScopedBookmark,
        forgetBookmark: @escaping (URL) -> Void
    ) {
        self.fileAccess = fileAccess
        self.resolveBookmark = resolveBookmark
        self.forgetBookmark = forgetBookmark
    }

    /// Runs `write` while holding the security-scoped access a sandboxed build
    /// needs to write `url`. In a sandboxed build `startAccessingSecurityScoped\
    /// Resource()` only grants access on a bookmark-resolved (or this-session
    /// panel-granted) URL, so the bare URL alone could fail. Prefers the file's
    /// own bookmark; for a brand-new untitled file written into a user-chosen
    /// default folder — which has no per-file bookmark yet — it falls back to the
    /// chosen FOLDER's bookmark and holds that scope across the write, so a
    /// background autosave doesn't fail with a permission error on every tick.
    /// With no bookmark at all it uses the bare URL unchanged. `write` receives
    /// the URL to write to: the bookmark-resolved file URL when one exists, else
    /// `url` (a file written under its parent folder's scope keeps its own path).
    func write(to url: URL, _ write: (_ targetURL: URL) throws -> Void) throws {
        if let fileBookmark = resolvedBookmarkIfAvailable(for: url) {
            try fileAccess.withAccess(to: fileBookmark.url) { try write(fileBookmark.url) }
        } else if let folderBookmark = resolvedBookmarkIfAvailable(for: url.deletingLastPathComponent()) {
            try fileAccess.withAccess(to: folderBookmark.url) { try write(url) }
        } else {
            try fileAccess.withAccess(to: url) { try write(url) }
        }
    }

    /// A bookmarked file can move while a tab is still displaying its old
    /// path. Keep in-place saves bound to that path until the editor adopts the
    /// new location. Save As still writes to an explicitly chosen destination.
    func writeDocument(
        _ document: inout MarkdownDocument, to url: URL,
        save: (inout MarkdownDocument, URL) throws -> Void,
        afterSave: (URL) throws -> Void = { _ in }
    ) throws {
        let requestedPath = url.canonicalDocumentPath
        let isInPlace = document.fileURL?.canonicalDocumentPath == requestedPath
        try write(to: url) { target in
            guard target.canonicalDocumentPath == requestedPath else {
                throw MarkdownFileService.FileError.externalDeletionDetected
            }
            var writing = document
            if isInPlace {
                // Keep the conflict comparison armed for equivalent spellings
                // of the same path while holding the resolved bookmark's scope.
                writing.fileURL = target
            }
            try save(&writing, target)
            document = writing
            try afterSave(document.fileURL ?? target)
        }
    }

    func resolvedBookmarkIfAvailable(for url: URL) -> ResolvedSecurityScopedBookmark? {
        do {
            let resolved = try resolveBookmark(url)
            // A bookmark follows its file, so one whose file was moved to the Trash resolves
            // into the Trash. Following it would load and autosave into a folder the user
            // empties, hiding every later edit; treat the file as gone from its own path
            // instead, which the save and external-change paths report as a deletion. A
            // file the user opened from the Trash on purpose keeps resolving there.
            if resolved.url.isInsideTrashFolder, !url.isInsideTrashFolder { return nil }
            return resolved
        } catch SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing {
            return nil
        } catch {
            // A stored bookmark that fails to resolve — corrupt data, made on a
            // different machine, or one the OS rejects with
            // NSFileReadCorruptFileError ("isn't in the correct format") — must
            // not block opening a file the user explicitly selected. Drop the
            // bad bookmark and fall back to direct URL access; a fresh bookmark
            // is recorded on the next successful open.
            forgetBookmark(url)
            return nil
        }
    }
}

extension URL {
    /// Resolve a document and the nearest folder that exists, including when the
    /// file itself is missing or has yet to be created by Save As.
    var canonicalDocumentPath: URL {
        let resolved = resolvingSymlinksInPath().standardizedFileURL
        guard resolved.pathComponents.count > 1 else { return resolved }
        var folder = resolved.deletingLastPathComponent()
        var missing = [resolved.lastPathComponent]
        while folder.pathComponents.count > 1, !FileManager.default.fileExists(atPath: folder.path) {
            missing.append(folder.lastPathComponent)
            folder.deleteLastPathComponent()
        }
        return missing.reversed().reduce(folder.resolvingSymlinksInPath()) {
            $0.appendingPathComponent($1, isDirectory: false)
        }.standardizedFileURL
    }

    /// Whether the path lies in a Trash folder: `~/.Trash`, or a volume's `.Trashes`.
    var isInsideTrashFolder: Bool {
        standardizedFileURL.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }
}
