import AppKit

final class MarkdownTextViewContainer: NSView {
    let textView: MarkdownTextView
    var documentURL: URL? {
        didSet {
            guard documentURL != oldValue else { return }
            localImages.resetPreviews()
            scheduleRenderingForDocumentURLChange()
        }
    }

    var localImages = LocalImageAccessState()
    var preferredLineEnding: LineEnding = .none
    var footnoteHistory = MarkdownFootnoteNavigation.History()
    var pendingSelectionReveal: (version: Int, selection: NSRange)?
    var pendingEmphasisPair: MarkdownPairedDelimiterTyping.EmphasisPair?
    var installedDocumentSessionID: UUID?
    var activeEditorTab: EditorTabSession?
    var inactiveEditorTabs: [UUID: EditorTabSession] = [:]
    var isChangingDocumentTab = false
    var pendingDocumentViewport: (version: Int, viewport: EditorTabViewport)?
    var documentPositions: EditorDocumentPositions? {
        didSet { documentPositions?.editor = self }
    }

    var isSavingTableCell = false
    var renderSettings: EditorRenderSettings = .default {
        didSet {
            guard renderSettings != oldValue else { return }
            refreshRenderer()
            textView.tableToolbar?.updatePalette(renderSettings.palette)
            applyMarkdownRendering(preservingSelection: true)
            textView.invalidateSourceLineNumbers()
        }
    }

    var syntaxOptions: MarkdownSyntaxOptions = .default {
        didSet {
            guard syntaxOptions != oldValue else {
                return
            }

            refreshRenderer()
            applyMarkdownRendering(preservingSelection: true)
        }
    }

    var sourceCodeMode: Bool = false {
        willSet {
            // The source selection must come from the cell just clicked,
            // while its grid and editing coordinates still exist.
            if newValue, !sourceCodeMode { textView.openPendingTableCell() }
        }
        didSet {
            guard sourceCodeMode != oldValue else { return }
            tableSourceInput = .init()
            textView.inlineEntry = nil
            navigatedBlockEdge = nil
            writingViewportAnchor = nil
            applyRenderingPreservingViewportAnchor()
            textView.needsDisplay = true
        }
    }

    var pendingTypewriterRecenter: DispatchWorkItem?
    var preservesTypewriterReadingPosition = false
    var writingViewportAnchor: (version: Int, selection: NSRange, anchor: ModeViewportAnchor)?
    var typewriterMode: Bool = false {
        didSet {
            guard typewriterMode != oldValue else { return }
            cancelTypewriterRecenter()
            writingViewportAnchor = nil
            preservesTypewriterReadingPosition = false
            scrollView.setTypewriterMode(typewriterMode)
            recenterCursorIfNeeded()
        }
    }

    var focusMode: Bool = false {
        didSet {
            if focusMode != oldValue {
                applyMarkdownRendering(preservingSelection: true)
            }
        }
    }

    var activeLineHighlightEnabled: Bool = false {
        didSet {
            if activeLineHighlightEnabled != oldValue {
                applyMarkdownRendering(preservingSelection: true)
            }
        }
    }

    var layoutOptions: EditorLayoutOptions = .default {
        didSet {
            guard layoutOptions != oldValue else {
                return
            }

            updateTextContainerInset()
            applyMarkdownRendering(preservingSelection: true)
        }
    }

    // The container's extensions share this TextKit stack.
    let scrollView = MarkdownCanvasScrollView()
    let sourceTextStorage = MarkdownTextStorage()
    let contentStorage = NSTextContentStorage()
    let layoutManager = NSTextLayoutManager()
    let textContainer = NSTextContainer()
    var renderer = MarkdownAttributeRenderer()
    let renderScheduler: RenderScheduler
    let openURL: (URL) -> Void
    var openLocalDocumentLink: ((URL, String?) -> Bool)?
    var folderLinks: FolderLinkActions?
    var pendingLinkedHeading: WorkspaceHeadingReveal?
    var newDocumentFocusRequest: MarkdownNewDocumentFocusRequest?
    let selectImageURL: @MainActor () -> URL?
    let requestLineNumber: @MainActor (NSWindow?, Int) -> Int?
    var revealDocumentInFinder: ([URL]) -> Void
    var shareDocument: @MainActor (URL, NSView) -> Void
    var lastRenderedSnapshot: RenderSnapshot?
    /// The first render may run before layout has a window and a real width.
    /// `viewDidMoveToWindow` uses this to restyle the first visible frame.
    private var hasRenderedInWindow = false
    var isCommittingRenderedParseState = false
    var lastRenderedDocument: ParsedMarkdown? {
        didSet {
            guard !isCommittingRenderedParseState else { return }
            lastRenderedBlockIndex = nil
            lastRenderedSpanIndex = nil
            refreshLastRenderedDerivedState(document: lastRenderedDocument)
        }
    }

    var lastRenderedMathRangeIndex: MarkdownMathRangeIndex?
    var lastRenderedReparseBlocks: [MarkdownBlock]?
    var lastRenderedBlockIndex: MarkdownSourceRangeIndex?
    var lastRenderedSpanIndex: MarkdownSourceRangeIndex?
    var lastRenderedTableBlockRanges: [NSRange]?
    var lastRenderedFencedCodeBlockRanges: [NSRange]?
    var lastRenderedSourceOrderedSpans: [MarkdownSpan]?
    var lastRenderedContainsMathBlock = false
    var lastRenderedContainsFencedCodeBlock = false
    // Sorted source-order range lists retained so the next render's derived
    // state can be spliced from an incremental edit rather than recomputed over
    // the whole document. `lastRenderedContainsMathBlock` is derived from
    // `lastRenderedMathBlockRanges.isEmpty`; the exclusion / math-region ranges
    // back `spellCheckLayoutDelegate.exclusionIndex` and `lastRenderedMathRangeIndex`.
    // See `refreshLastRenderedDerivedState` and `spliceLastRenderedDerivedState`.
    var lastRenderedMathBlockRanges: [NSRange]?
    var lastRenderedCodeExclusionRanges: [NSRange]?
    var lastRenderedMathRegionRanges: [NSRange]?
    /// Counts renders whose derived state was spliced incrementally rather than
    /// recomputed whole. Read by the differential test to prove the sweep
    /// exercises the splice path instead of silently full-recomputing.
    var derivedStateSpliceCount = 0
    /// How each render resolved its parse; read by the typing-sweep test.
    var parseStatistics = ParseStatistics()
    /// Whether the last rendered document contains a `[![` badge opener; nil until a
    /// render computes it. While false, an edit that adds none skips the badge pass.
    var lastRenderedHasBadgeOpener: Bool?
    // Cached alongside the parsed document so the renderer doesn't re-scan
    // them on every render; see editor-perf-architecture memory note.
    var lastRenderedNestedEmphasisSpans: [MarkdownSpan]?
    var lastRenderedNestedLinkSpans: [MarkdownSpan]?
    var lastRenderedSourceOrderedNestedEmphasisSpans: [MarkdownSpan]?
    var lastRenderedSourceOrderedNestedLinkSpans: [MarkdownSpan]?
    var lastRenderedLinkedImages: [MarkdownParser.LinkedImage]?
    var lastRenderedSourceOrderedLinkedImages: [MarkdownParser.LinkedImage]?
    /// Source ranges of spans that cross a soft line break (multi-line emphasis,
    /// link, or inline math), captured per render. An edit inside one of these
    /// changes lines that the edited line does not show, so the reparse takes
    /// the whole paragraph; see `MarkdownEditTracker.recordEdit`. Few per
    /// document, so the per-keystroke containment check is cheap.
    var lastRenderedMultiLineSpanRanges: [NSRange] = [] {
        didSet { currentMultiLineSpanRanges = lastRenderedMultiLineSpanRanges }
    }

    /// The same spans in the coordinates of the current text, carried through each edit since
    /// the last render.
    var currentMultiLineSpanRanges: [NSRange] = []
    var cachedOutlineItems: [MarkdownOutlineItem]?
    var cachedOutlineTextVersion: Int = -1
    /// Memo for the selection-only cache hit's whole-source `$$` scan, keyed
    /// by `textVersion` (see `coversDisplayMathConstructsMemoized`).
    var coversDisplayMathMemoVersion: Int = -1
    var coversDisplayMathMemoResult = true
    /// An arrow can put the caret outside a code panel, rule or contents list. Typing
    /// the final marker can put it at the same offset, still inside the line
    /// (e.g. the first three stars of ***bold italic***).
    var navigatedBlockEdge: Int? {
        didSet {
            let length = sourceTextStorage.length
            guard length > 0, oldValue != navigatedBlockEdge, oldValue == length || navigatedBlockEdge == length,
                  !sourceCodeMode, !isApplyingRendering, !isApplyingExternalUpdate, !isApplyingStructuredEdit,
                  textView.hasCurrentRenderedSource, textView.hasBlockWritingEdge(at: length) else { return }
            // Only the last fragment changes. No source edit is necessary
            // to place a native caret on the line below the drawn object.
            let last = NSRange(location: length - 1, length: 1)
            textView.layoutManager?.invalidateLayout(forCharacterRange: last, actualCharacterRange: nil)
        }
    }

    /// Monotonic counter bumped by `textStorageEditTracker` on every
    /// character edit (typing/undo/redo/cut/paste/programmatic). Compared
    /// against `lastRenderedTextVersion` for O(1) cache validity checks.
    var textVersion: Int = 0 {
        didSet {
            navigatedBlockEdge = nil
            textView.inlineEntry = nil
            pendingEmphasisPair = nil
            if isApplyingExternalUpdate { pendingInlineFormat = nil }
        }
    }

    var tableSourceInput = MarkdownTableSourceInput()
    var lastRenderedTextVersion: Int = -1
    var taskContextParse: (version: Int, syntax: MarkdownSyntaxOptions, document: ParsedMarkdown)?
    var textStorageEditTracker: MarkdownTextStorageEditTracker?
    /// Strong owner of the layout-manager delegate that hides spell-check
    /// underlines inside code/math (the layout manager holds it weakly).
    let spellCheckLayoutDelegate = MarkdownSpellCheckLayoutDelegate()
    /// Pending work item that re-enables text-container width tracking after
    /// resize settles; during the burst TextKit keeps the previous layout width.
    var pendingTextContainerWidthRestore: DispatchWorkItem?
    /// True while a post-launch resize burst defers TextKit width tracking.
    var isDeferringWidthTracking = false
    var tableCellViewportAnchor: TableCellViewportAnchor?
    var tableCellViewportRevision: UInt64 = 0
    /// Last unscaled viewport width. A scroller can appear during a pinch;
    /// the canvas must keep the layout from before that geometry change.
    var naturalViewportWidth: CGFloat?
    var canvasWidthPin: CanvasWidthPin?
    var isUpdatingCanvasLayout = false
    var isLiveMagnifying = false
    /// Which part of the text was edited since the last render; see `MarkdownEditTracker`.
    let reparseTracker = MarkdownEditTracker()
    var pendingReparseRange: NSRange? {
        get { reparseTracker.pendingRange }
        set { reparseTracker.pendingRange = newValue }
    }

    var lastConsumedReparseRange: NSRange? {
        get { reparseTracker.lastConsumedRange }
        set { reparseTracker.lastConsumedRange = newValue }
    }

    /// Forces a full reparse next render; see `MarkdownEditTracker.recordEdit`.
    var pendingForceFullReparse: Bool {
        get { reparseTracker.forcesFullReparse }
        set { reparseTracker.forcesFullReparse = newValue }
    }

    var isApplyingExternalUpdate = false
    var isApplyingRendering = false
    /// A render was asked for while the text storage was processing an edit.
    var renderAwaitsProcessedEdit = false
    var structuredEditStart: (version: Int, selection: [NSValue], source: String)?
    var pendingTabChange: (() -> Void)?
    var isApplyingStructuredEdit: Bool { structuredEditStart != nil }
    weak var structuredHistoryManager: UndoManager?
    var pendingStructuredUndoSelection: MarkdownStructuredUndoSelection?
    var tableContextAvailable = false
    var tableContextAvailabilityChanged: ((Bool) -> Void)?
    var editorFocusChanged: ((MarkdownEditorFocus) -> Void)?
    var taskContextAvailable = false
    var taskContextAvailabilityChanged: ((Bool) -> Void)?
    var codeBlockContextAvailable = false
    var codeBlockContextAvailabilityChanged: ((Bool) -> Void)?
    var formatAvailability: MarkdownFormatAvailability?
    var formatAvailabilityChanged: ((MarkdownFormatAvailability) -> Void)?
    /// Formatting chosen with nothing to enclose yet, and the text it was chosen in.
    var pendingInlineFormat: (format: MarkdownPendingInlineFormat, version: Int, sourceLength: Int)?

    init(
        frame frameRect: NSRect = .zero,
        openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
        selectImageURL: @escaping @MainActor () -> URL? = MarkdownTextViewContainer.selectImageURLFromPanel,
        requestLineNumber: @escaping @MainActor (NSWindow?, Int) -> Int? = MarkdownTextViewContainer
            .requestLineNumberFromPanel,
        renderScheduler: RenderScheduler = RenderScheduler(),
        localImageReader: LocalImageFileReader = LocalImageFileReader(),
        revealDocumentInFinder: @escaping ([URL]) -> Void = {
            NSWorkspace.shared.activateFileViewerSelecting($0)
        },
        shareDocument: @escaping @MainActor (URL, NSView) -> Void = MarkdownTextViewContainer.shareURLFromPicker
    ) {
        self.openURL = openURL
        self.selectImageURL = selectImageURL
        self.requestLineNumber = requestLineNumber
        self.renderScheduler = renderScheduler
        self.localImages = LocalImageAccessState(reader: localImageReader)
        self.revealDocumentInFinder = revealDocumentInFinder
        self.shareDocument = shareDocument
        contentStorage.textStorage = sourceTextStorage
        contentStorage.addTextLayoutManager(layoutManager)
        layoutManager.textContainer = textContainer

        textView = MarkdownTextView(frame: .zero, textContainer: textContainer)

        super.init(frame: frameRect)

        configureContainer()
    }

    required init?(coder: NSCoder) {
        openURL = { NSWorkspace.shared.open($0) }
        selectImageURL = MarkdownTextViewContainer.selectImageURLFromPanel
        requestLineNumber = MarkdownTextViewContainer.requestLineNumberFromPanel
        renderScheduler = RenderScheduler()
        revealDocumentInFinder = { NSWorkspace.shared.activateFileViewerSelecting($0) }
        shareDocument = MarkdownTextViewContainer.shareURLFromPicker
        contentStorage.textStorage = sourceTextStorage
        contentStorage.addTextLayoutManager(layoutManager)
        layoutManager.textContainer = textContainer

        textView = MarkdownTextView(frame: .zero, textContainer: textContainer)

        super.init(coder: coder)

        configureContainer()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func layout() {
        super.layout()
        // The first render (makeNSView/updateNSView) runs before the view has
        // been laid out, when bounds.width is 0, so it renders against a
        // placeholder column and TextKit can't display it at the real width until
        // its own deferred background layout eventually settles (seconds later) —
        // the blank-on-open bug. `layout()` is AppKit's "you now have a real
        // size" callback. Gating on bounds.width > 0 guarantees this never
        // re-introduces a zero-width render; the one-shot flag keeps it from
        // re-firing.
        guard window != nil, !hasRenderedInWindow, bounds.width > 0 else { return }
        hasRenderedInWindow = true
        renderFirstInWindowPass()
    }

    override func setFrameSize(_ newSize: NSSize) {
        guard frame.width != newSize.width else {
            super.setFrameSize(newSize)
            return
        }

        guard hasRenderedInWindow else {
            super.setFrameSize(newSize)
            // First sizing belongs to window installation, not a user-visible
            // resize burst. Keep TextKit tracking the real text-view width so
            // the first in-window render lays out against the displayed column.
            updateTextContainerInset()
            textView.textContainer?.widthTracksTextView = true
            invalidateVisibleEditorDisplay()
            return
        }

        // Freeze TextKit relayout during the resize burst: turn off
        // widthTracksTextView and keep the previous text-container inset so the
        // text container's wrap width and column origin stay stable while the
        // textView's frame changes. Without this, every animation frame can
        // invalidate and relayout visible fragments. Window zoom/maximize
        // animations can produce many intermediate frame sizes, including
        // actual text-column changes, so all post-launch resizes take the same
        // deferred path and pay one final relayout in
        // `finalizeDeferredWidthTracking`.
        let startingResize = !isDeferringWidthTracking
        isDeferringWidthTracking = true
        textView.textContainer?.widthTracksTextView = false
        // SwiftUI can reset the clip origin before its split view changes our
        // frame. Keep the old grid on screen until the new grid has laid out.
        if startingResize, tableCellViewportAnchor.flatMap(restoreTableCellViewport) == nil {
            rememberTableCellViewport()
        }
        super.setFrameSize(newSize)
        pendingTextContainerWidthRestore?.cancel()
        let restore = DispatchWorkItem { [weak self] in
            guard let self else { return }
            finalizeDeferredWidthTracking()
        }
        pendingTextContainerWidthRestore = restore
        // 100 ms is well past the typical sidebar animation duration and
        // short enough that any unanticipated long-running resize still
        // gets its layout back fast.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: restore)

        // Do not schedule Markdown rendering during the resize burst. The
        // normal render scheduler's one-frame debounce is shorter than many
        // live-resize frame intervals, so it can still fire mid-animation and
        // rebuild expensive presentation assets such as table grid images.
        // `finalizeDeferredWidthTracking` renders once after the burst settles.
        invalidateVisibleEditorDisplay()
    }

    private func configureContainer() {
        textView.markdownContainer = self
        configureDiagramRefresh()
        configureRemoteImageRefresh()
        configureTextView()
        configureScrollView()
        configureCommandObservers()
    }
}
