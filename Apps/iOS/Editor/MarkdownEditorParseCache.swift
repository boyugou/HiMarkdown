import EditorKit
import MarkdownCore
import MarkdownRender
import UIKit

/// Only immutable source and parser output cross the boundary to the editor.
struct MarkdownOpeningParse: Sendable {
    let options: MarkdownSyntaxOptions
    let state: MarkdownParseState
    let statistics: ParseStatistics

    init(source: String, options: MarkdownSyntaxOptions) {
        var source = source
        source.makeContiguousUTF8()
        var statistics = ParseStatistics()
        self.options = options
        state = MarkdownParser(syntaxOptions: options)
            .resolveParse(source: source, prior: nil, pendingRange: nil, spliceAllowed: false, statistics: &statistics)
            .state
        self.statistics = statistics
    }
}

/// Tracks native character edits between parse requests from the keyboard, toolbar and renderer.
@MainActor
final class MarkdownEditorParseCache: NSObject {
    private let storage: NSTextStorage
    private var parser: MarkdownParser
    private let edits = MarkdownEditTracker()
    private var state: MarkdownParseState? {
        didSet {
            cachedOutline = nil
            cachedRotorTargets = nil
        }
    }

    private var cachedOutline: DocumentOutline?
    private var cachedRotorTargets: DocumentRotorTargets?
    private(set) var renderIndex: MarkdownEditorRenderIndex?
    /// The last painted selection and all unpainted windows in current UTF-16 coordinates.
    /// Toolbar lookups may consume several parse windows before the renderer gets a turn.
    private(set) var paintedSelection: NSRange?
    private var dirtyWindows: [NSRange] = []
    private var parsedRevision: UInt64 = 0
    private(set) var statistics = ParseStatistics()
    private(set) var characterRevision: UInt64 = 0

    init(storage: NSTextStorage, syntaxOptions: MarkdownSyntaxOptions) {
        self.storage = storage
        self.parser = MarkdownParser(syntaxOptions: syntaxOptions)
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(storageChanged(_:)),
            name: NSTextStorage.willProcessEditingNotification,
            object: storage
        )
    }

    func reset(syntaxOptions: MarkdownSyntaxOptions) {
        parser = MarkdownParser(syntaxOptions: syntaxOptions)
        state = nil
        renderIndex = nil
        paintedSelection = nil
        dirtyWindows.removeAll()
        edits.clear()
    }

    @objc private func storageChanged(_ notification: Notification) {
        guard storage.editedMask.contains(.editedCharacters) else { return }
        characterRevision &+= 1
        guard let renderIndex else { return }
        let range = storage.editedRange
        let delta = storage.changeInLength
        let source = storage.string
        let ns = source as NSString
        guard MarkdownSelectionRangeValidator.isValid(range, sourceLength: ns.length),
              range.length >= delta else {
            paintedSelection = nil
            edits.recordFullReparse()
            return
        }
        // Newly inserted interior lines are outside the old block model. A
        // paste spanning more than the first line needs a full parse.
        if range.length > 0,
           NSMaxRange(range) > NSMaxRange(ns.lineRange(for: NSRange(location: range.location, length: 0))) {
            paintedSelection = nil
            edits.recordFullReparse()
            return
        }
        guard !edits.forcesFullReparse else { return }
        if let previous = paintedSelection {
            paintedSelection = MarkdownEditTracker.remapped(previous, throughEditOf: range, delta: delta)
            dirtyWindows = MarkdownEditorRenderIndex.merged(dirtyWindows.map {
                MarkdownEditTracker.remapped($0, throughEditOf: range, delta: delta)
            } + [range])
        }
        edits.remap(forEditedRange: range, delta: delta)
        let replaced = NSRange(location: range.location, length: range.length - delta)
        edits.recordEdit(
            affectedRange: replaced,
            source: source,
            parsed: renderIndex.planningState,
            sourceCodeMode: false
        )
    }

    /// A live-view lookup can use the parse immediately between edits. During
    /// beginEditing/endEditing the text can already differ before the storage
    /// posts its notification, so read the actual source in that case.
    func current() -> MarkdownParseState {
        if storage.editedMask.contains(.editedCharacters) {
            // The notification may still be pending, or this transaction may have
            // changed the text again since it fired. Its ranges cannot be consumed yet.
            let source = storage.string
            if let state, state.document.source.isLiterallyEqual(to: source) { return state }
            return parseSnapshot(source)
        }
        if let state, parsedRevision == characterRevision { return state }
        let resolution = parser.resolveParse(
            source: storage.string,
            prior: state?.asPrior,
            pendingRange: edits.pendingRange,
            spliceAllowed: !edits.forcesFullReparse,
            statistics: &statistics
        )
        let result = resolution.state
        let index = MarkdownEditorRenderIndex(result, previous: renderIndex, window: resolution.incrementalWindow)
        if paintedSelection != nil {
            if let window = resolution.incrementalWindow, let previous = renderIndex,
               let affected = Self.affectedRange(for: window, previous: previous, current: index) {
                dirtyWindows = MarkdownEditorRenderIndex.merged(dirtyWindows + [affected])
            } else {
                paintedSelection = nil
            }
        }
        state = result
        renderIndex = index
        parsedRevision = characterRevision
        edits.consume()
        return result
    }

    /// Build headings on demand. An open storage transaction can still change
    /// before its revision advances, so only retain outlines from settled text.
    func outline() -> DocumentOutline {
        let editing = storage.editedMask.contains(.editedCharacters)
        if !editing, let cachedOutline, parsedRevision == characterRevision { return cachedOutline }
        let parsed = current()
        // Cross-line emphasis is collected across paragraph or quote runs.
        // Heading titles use their indexed inline spans. Scanning every wrapped
        // paragraph for each row would make a long outline quadratic.
        let outline = DocumentOutline(parsed, projection: textProjection(for: parsed, includesParagraphEmphasis: false))
        if !editing { cachedOutline = outline }
        return outline
    }

    func rotorTargets() -> DocumentRotorTargets {
        let editing = storage.editedMask.contains(.editedCharacters)
        if !editing, let cachedRotorTargets, parsedRevision == characterRevision { return cachedRotorTargets }
        let targets = DocumentRotorTargets(current())
        if !editing { cachedRotorTargets = targets }
        return targets
    }

    func textProjection() -> MarkdownClipboardProjection {
        textProjection(for: current(), includesParagraphEmphasis: true)
    }

    private func textProjection(
        for parsed: MarkdownParseState,
        includesParagraphEmphasis: Bool
    ) -> MarkdownClipboardProjection {
        // An open storage transaction has its own transient parse and source ranges.
        let index = storage.editedMask.contains(.editedCharacters) ? nil : renderIndex
        return MarkdownClipboardProjection(
            document: parsed.document, options: parser.syntaxOptions,
            orderedBlocks: parsed.sourceOrderedBlocks, blockIndex: index?.blockIndex,
            orderedSpans: parsed.sourceOrderedSpans, spanIndex: index?.spanIndex,
            nestedEmphasis: includesParagraphEmphasis ? parsed.nestedEmphasis : [],
            multiLineRanges: includesParagraphEmphasis ? (index?.multiLineSpans ?? parsed.multiLineSpanRanges) : []
        )
    }

    /// Explicit-source callers may be inspecting another snapshot. Its ranges must
    /// never be installed in the live editor or consume pending storage changes.
    func resolve(_ source: String) -> MarkdownParseState {
        if let state, state.document.source.isLiterallyEqual(to: source) { return state }
        if source.isLiterallyEqual(to: storage.string) { return current() }
        return parseSnapshot(source)
    }

    func prepareForOpening(_ source: String) async -> MarkdownOpeningParse? {
        guard !source.isEmpty else { return nil }
        let options = parser.syntaxOptions
        return await Task.detached(priority: .userInitiated) {
            MarkdownOpeningParse(source: source, options: options)
        }.value
    }

    func parseForOpening(_ source: String, prepared: MarkdownOpeningParse?) -> MarkdownParseState {
        let result: MarkdownOpeningParse
        if let prepared, prepared.options == parser.syntaxOptions,
           prepared.state.document.source.isLiterallyEqual(to: source) {
            result = prepared
        } else {
            result = MarkdownOpeningParse(source: source, options: parser.syntaxOptions)
        }
        statistics.fullParses += result.statistics.fullParses
        statistics.nestedFullScans += result.statistics.nestedFullScans
        return result.state
    }

    func adoptOpenedDocument(_ parsed: MarkdownParseState, index: MarkdownEditorRenderIndex) -> Bool {
        guard !storage.editedMask.contains(.editedCharacters),
              parsed.document.source.isLiterallyEqual(to: storage.string) else { return false }
        state = parsed
        renderIndex = index
        parsedRevision = characterRevision
        edits.consume()
        return true
    }

    private func parseSnapshot(_ source: String) -> MarkdownParseState {
        parser.resolveParse(
            source: source,
            prior: nil,
            pendingRange: nil,
            spliceAllowed: false,
            statistics: &statistics
        ).state
    }

    private static func affectedRange(
        for window: MarkdownIncrementalWindow,
        previous: MarkdownEditorRenderIndex,
        current: MarkdownEditorRenderIndex
    ) -> NSRange? {
        let slice = window.safeRange
        guard previous.footnoteBodies == current.footnoteBodies else { return nil }
        let oldSlice = NSRange(location: slice.location, length: slice.length - window.lengthDelta)
        guard let old = previous.editRange(for: oldSlice), let new = current.editRange(for: slice) else { return nil }
        // The whole edit lies inside the slice. Its expanded start stays fixed and its
        // expanded end shifts by the net delta, even when several keystrokes were spliced.
        return NSUnionRange(NSRange(location: old.location, length: old.length + window.lengthDelta), new)
    }

    /// Nil requests a full render. Keep separated windows disjoint through the UIKit apply.
    func renderWindows(selection: NSRange) -> [NSRange]? {
        guard let previous = paintedSelection, let renderIndex else { return nil }
        let contents = dirtyWindows.isEmpty ? [] : renderIndex.contentsRanges
        let affectedEdits = dirtyWindows.map {
            MarkdownRenderRange.paragraphsAffectedByHardBreakEdit($0, in: renderIndex.source)
        }
        return MarkdownEditorRenderIndex.merged((affectedEdits + contents + [previous, selection]).map {
            renderIndex.presentationRange(for: $0)
        })
    }

    func didPaint(selection: NSRange) {
        paintedSelection = selection
        dirtyWindows.removeAll(keepingCapacity: true)
    }
}
