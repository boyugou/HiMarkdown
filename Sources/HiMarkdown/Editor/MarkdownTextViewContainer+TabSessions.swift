import AppKit
import EditorKit

@MainActor
struct EditorTabSession {
    let undoManager = UndoManager()
    var presentation: EditorTabPresentation?
}

struct EditorTabPresentation {
    let source: String
    let ranges: [NSValue]
    let affinity: NSSelectionAffinity
    let navigatedBlockEdge: Int?
    let viewport: EditorTabViewport
    let footnoteHistory: MarkdownFootnoteNavigation.History
}

struct EditorTabViewport {
    struct Layout: Equatable {
        let width: CGFloat
        let sourceMode: Bool
        let settings: EditorRenderSettings
        let syntax: MarkdownSyntaxOptions
    }

    let origin: NSPoint
    let anchor: MarkdownTextViewContainer.ModeViewportAnchor?
    /// Nil for a place that was not measured in this editor.
    let layout: Layout?
}

extension MarkdownTextViewContainer {
    private var currentTabLayout: EditorTabViewport.Layout {
        .init(
            width: currentTextColumnWidth(),
            sourceMode: sourceCodeMode,
            settings: renderSettings,
            syntax: syntaxOptions
        )
    }

    /// One TextKit surface serves the window. Give each open document its own
    /// AppKit undo registrations and source-space location on that surface.
    func installDocumentSession(_ sessionID: UUID?) {
        guard installedDocumentSessionID != sessionID else { return }
        // Accept any remaining candidate while the view still has the
        // outgoing document's binding and undo manager.
        confirmComposition()
        finishOutgoingDocumentInteraction()
        textView.breakUndoCoalescing()
        if let outgoingID = installedDocumentSessionID, var outgoing = activeEditorTab {
            if !isChangingDocumentTab { outgoing.presentation = currentTabPresentation() }
            inactiveEditorTabs[outgoingID] = outgoing
        }
        pendingSelectionReveal = nil
        textView.inlineEntry = nil
        tableSourceInput = .init()
        navigatedBlockEdge = nil
        footnoteHistory = .init()
        pendingDocumentViewport = nil
        localImages.resetPreviews()
        renderer.imageCache.beginDocument(sessionID)
        installedDocumentSessionID = sessionID
        activeEditorTab = sessionID.map { inactiveEditorTabs.removeValue(forKey: $0) ?? EditorTabSession() }
        isChangingDocumentTab = true
        pendingEmphasisPair = nil
    }

    private func currentTabPresentation() -> EditorTabPresentation {
        let origin = scrollView.contentView.bounds.origin
        let viewport = pendingDocumentViewport.flatMap { $0.version == textVersion ? $0.viewport : nil }
            ?? EditorTabViewport(
                origin: origin,
                anchor: origin == .zero ? nil : captureModeViewportAnchor(),
                layout: currentTabLayout
            )
        return EditorTabPresentation(
            source: textView.string,
            ranges: textView.selectedRanges,
            affinity: textView.selectionAffinity,
            navigatedBlockEdge: navigatedBlockEdge,
            viewport: viewport,
            footnoteHistory: footnoteHistory
        )
    }

    func presentation(for sessionID: UUID) -> EditorTabPresentation? {
        guard installedDocumentSessionID == sessionID, !isChangingDocumentTab else {
            return inactiveEditorTabs[sessionID]?.presentation
        }
        return currentTabPresentation()
    }

    func discardClosedDocumentSessions(keeping openIDs: Set<UUID>) {
        let previousCount = inactiveEditorTabs.count
        inactiveEditorTabs = inactiveEditorTabs.filter { openIDs.contains($0.key) }
        if inactiveEditorTabs.count < previousCount { renderer.imageCache.discardEmbeddedImages(keeping: openIDs) }
    }

    func scrollToTabViewportOrigin(_ origin: NSPoint) {
        let clip = scrollView.contentView
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    func restoreDocumentTabViewport() {
        // Before the first layout there is no viewport to place.
        guard let pending = pendingDocumentViewport, scrollView.contentView.bounds.height > 0 else { return }
        pendingDocumentViewport = nil
        guard pending.version == textVersion else { return }
        if let anchor = pending.viewport.anchor {
            restoreModeViewportAnchor(
                anchor,
                ensuringLayout: pending.viewport.layout != currentTabLayout,
                previousOriginY: pending.viewport.origin.y
            )
        } else {
            scrollToTabViewportOrigin(pending.viewport.origin)
        }
    }
}
