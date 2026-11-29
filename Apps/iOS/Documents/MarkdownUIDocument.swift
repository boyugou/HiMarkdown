import UIKit
import MarkdownCore

/// A `UIDocument` over a plain `.md` file. The on-disk bytes are the verbatim
/// Markdown source; this type only bridges them to/from a `String` for the
/// editor, preserving a consistent original line ending (a mixed or absent
/// newline normalizes to LF) and the file's original text encoding and BOM
/// (UTF-8 / UTF-16 / UTF-32), reapplied on write.
///
/// Using `UIDocument` gives coordinated reads/writes, autosave, conflict
/// handling, and open-in-place from the Files app and iCloud Drive for free —
/// the substrate the document browser and Handoff build on.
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

    /// Resolves an iCloud conflict by keeping the current (most recently
    /// edited) version and discarding the others — the simple policy for a
    /// plain-text note; the discarded versions remain in iCloud's version
    /// history. Returns true when a conflict existed.
    @discardableResult
    func resolveConflictKeepingCurrent() -> Bool {
        guard documentState.contains(.inConflict) else { return false }
        try? NSFileVersion.removeOtherVersionsOfItem(at: fileURL)
        NSFileVersion.unresolvedConflictVersionsOfItem(at: fileURL)?.forEach { $0.isResolved = true }
        return true
    }
}
