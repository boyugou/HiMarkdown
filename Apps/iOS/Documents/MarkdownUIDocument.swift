import MarkdownCore
import UIKit

/// A `UIDocument` over a plain `.md` file. The on-disk bytes are the verbatim
/// Markdown source; this type only bridges them to/from a `String` for the
/// editor, preserving a consistent original line ending (a mixed or absent
/// newline normalizes to LF) and the file's original text encoding and BOM
/// (UTF-8 / UTF-16 / UTF-32), reapplied on write.
///
/// `UIDocument` coordinates reads and writes with sync services and other apps,
/// saves in the background, and reports when another device changed the file.
class MarkdownUIDocument: UIDocument {
    /// The Markdown source, normalized to LF for the editor. The editor owns
    /// undo (through the text view); the host flags the document dirty via
    /// `updateChangeCount` so autosave persists committed edits. Lock-guarded:
    /// it is written on the main actor (per keystroke) and on UIDocument's
    /// background queue (`load`), and read on the background save queue
    /// (`contents`), so the property slot needs synchronization.
    private let sourceLock = NSLock()
    private var _source = ""
    var source: String {
        get { sourceLock.lock(); defer { sourceLock.unlock() }; return _source }
        set { sourceLock.lock(); _source = newValue; sourceLock.unlock() }
    }

    /// Line ending reapplied on write so saving a CRLF document doesn't silently
    /// rewrite every line to LF. A file with a single consistent ending (LF / CRLF
    /// / CR) round-trips; a file with MIXED or no line endings normalizes to LF,
    /// because the editor's LF projection has no single original ending to
    /// reconstruct (macOS, which edits the raw bytes, keeps mixed files verbatim).
    private(set) var lineEnding: LineEnding = .lf

    /// The original file encoding and byte-order mark, reapplied on write so a
    /// UTF-16 / UTF-32 / UTF-8-with-BOM note is not silently downgraded to
    /// UTF-8-without-BOM (changing its bytes) the moment it is edited. UTF-8/16/32
    /// all cover the full Unicode range, so re-encoding the edited text is
    /// lossless; the BOM is prepended explicitly because the decode used an
    /// explicit-endian encoding (which neither strips nor re-adds a BOM).
    private(set) var sourceEncoding: MarkdownFileEncoding = .utf8

    override func contents(forType typeName: String) throws -> Any {
        let text = lineEnding.normalizedTextForSaving(source)
        // UTF-8/16/32 represent all of Unicode, so this never fails for a file we
        // decoded; fall back to UTF-8 rather than throwing away the user's edit.
        guard let body = text.data(using: sourceEncoding.encoding) else {
            return Data(text.utf8)
        }
        return Data(sourceEncoding.bom) + body
    }

    /// Fires whenever `load(fromContents:)` runs AFTER the initial open —
    /// UIDocument reverts to new on-disk contents when iCloud syncs a change
    /// from another device. Without pushing the new source into the editor,
    /// the stale buffer's next autosave silently overwrote the remote edit.
    var onSourceReload: (@MainActor @Sendable (String) -> Void)?
    private var hasLoadedOnce = false

    override func load(fromContents contents: Any, ofType typeName: String?) throws {
        // The first load is consumed even when decoding falls back to empty:
        // otherwise the next (successful) load is treated as the initial one
        // and the editor never receives the reload push.
        defer { hasLoadedOnce = true }
        guard let data = contents as? Data else {
            source = ""
            return
        }
        guard let decoded = MarkdownFileEncoding.decode(data) else {
            // Fail closed: bytes that are not valid UTF-8 (and carry no recognized
            // BOM) are NOT lossily decoded. `String(decoding:as:)` would replace
            // each invalid byte with U+FFFD, and `contents(forType:)` would then
            // write those replacement characters back — silently corrupting a
            // non-UTF-8 file the moment it is saved. Surfacing a read error leaves
            // the file untouched instead.
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        let text = decoded.text
        sourceEncoding = decoded.encoding
        let detected = LineEnding.detect(in: text)
        lineEnding = (detected == .mixed || detected == .none) ? .lf : detected
        // The editor works in LF; the original ending is reapplied on write.
        switch detected {
        case .lf, .none:
            source = text
        case .crlf, .cr, .mixed:
            source = LineEnding.lf.normalizedTextForSaving(text)
        }
        if hasLoadedOnce {
            let reloaded = source
            // load(fromContents:) may run on UIDocument's background queue;
            // the editor callback is main-actor. Capture the closure value
            // itself (not self) for the hop.
            let callback = onSourceReload
            Task { @MainActor in
                callback?(reloaded)
            }
        }
    }

    /// The file was moved or renamed elsewhere while it is open here.
    var onMove: (@MainActor @Sendable (_ old: URL, _ new: URL) -> Void)?

    /// Gives the open file another place. `UIDocument` pauses editing when someone else
    /// moves the file; as its own presenter it hears about this move only from here.
    func move(to target: URL, completion: @escaping @Sendable ((any Error)?) -> Void) {
        performAsynchronousFileAccess {
            let source = self.fileURL
            var failure: NSError?
            var result = Result<Void, any Error>.success(())
            let coordinator = NSFileCoordinator(filePresenter: self)
            coordinator.coordinate(
                writingItemAt: source, options: .forMoving, writingItemAt: target, options: [], error: &failure
            ) { from, to in
                result = Result {
                    try FileManager.default.moveItem(at: from, to: to)
                    coordinator.item(at: from, didMoveTo: to)
                }
            }
            if let failure { result = .failure(failure) }
            if case .failure(let error) = result { completion(error); return }
            self.presentedItemDidMove(to: target)
            completion(nil)
        }
    }

    /// The file was deleted elsewhere while it is open here. `trash` is its place in
    /// the system's trash, if it went there.
    var onDeletion: (@MainActor @Sendable (_ trash: URL?) -> Void)?

    override func presentedItemDidMove(to newURL: URL) {
        let old = fileURL, onMove = onMove, onDeletion = onDeletion
        super.presentedItemDidMove(to: newURL)
        Task { @MainActor in
            // Deleting in the Files app is a move into a trash folder.
            if newURL.pathComponents.contains(".Trash") { onDeletion?(newURL) } else { onMove?(old, newURL) }
        }
    }

    /// `UIDocument` answers a deletion by writing the file again. That is right for text
    /// that was never saved; a document without any stays deleted.
    override func accommodatePresentedItemDeletion(completionHandler: @escaping @Sendable ((any Error)?) -> Void) {
        guard !hasUnsavedChanges, let onDeletion else {
            super.accommodatePresentedItemDeletion(completionHandler: completionHandler)
            return
        }
        completionHandler(nil)
        Task { @MainActor in onDeletion(nil) }
    }

    /// `UIDocument` does not write a file back that something removed without telling
    /// the app. Text that is only on screen goes into a new file at the same place.
    override func close(completionHandler: (@Sendable (Bool) -> Void)? = nil) {
        guard hasUnsavedChanges, !FileManager.default.fileExists(atPath: fileURL.path) else {
            super.close(completionHandler: completionHandler)
            return
        }
        save(to: fileURL, for: .forCreating) { _ in super.close(completionHandler: completionHandler) }
    }

    /// What other devices wrote while this one was changing the same text, newest
    /// first. The system keeps these versions until `forgetOtherVersions()`.
    func otherVersions() -> [OtherDocumentVersion] {
        (NSFileVersion.unresolvedConflictVersionsOfItem(at: fileURL) ?? [])
            .sorted { ($0.modificationDate ?? .distantPast) > ($1.modificationDate ?? .distantPast) }
            .compactMap { version in
                guard let contents = try? Data(contentsOf: version.url) else { return nil }
                return OtherDocumentVersion(
                    contents: contents, date: version.modificationDate, device: version.localizedNameOfSavingComputer
                )
            }
    }

    /// Ends the conflict. The text of the other versions is gone afterwards, so
    /// this runs only once the person has decided about them. If it fails, the
    /// document stays in conflict and the question comes back.
    func forgetOtherVersions() {
        performAsynchronousFileAccess {
            NSFileCoordinator(filePresenter: self).coordinate(
                writingItemAt: self.fileURL, options: .contentIndependentMetadataOnly, error: nil
            ) { url in
                NSFileVersion.unresolvedConflictVersionsOfItem(at: url)?.forEach { $0.isResolved = true }
                try? NSFileVersion.removeOtherVersionsOfItem(at: url)
            }
        }
    }
}

struct OtherDocumentVersion: Equatable {
    let contents: Data
    let date: Date?
    let device: String?
}
