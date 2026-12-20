import AppKit
import SwiftUI

extension MarkdownTextView {
    /// Popular languages surfaced at the top of the picker, ahead of the full
    /// sorted list, so common choices are one glance away. Order is intentional
    /// (most-used first), not alphabetical.
    static let popularCodeLanguages = [
        "swift", "python", "javascript", "typescript", "bash", "json",
        "html", "css", "rust", "go", "java", "c", "cpp", "sql", "yaml"
    ]

    /// On a click in a fenced code block's bottom-right language zone, opens a
    /// type-to-filter language picker; choosing one rewrites the block's info
    /// string in place via `setFencedCodeLanguageEdit` — the raw fence is never
    /// revealed. Returns true when the click was on a language zone (and handled).
    func handleCodeLanguageLabelClick(at point: NSPoint) -> Bool {
        guard let container = markdownContainer, var hit = codeBlockLanguageHitZone(at: point) else { return false }
        if container.lastRenderedTextVersion != container.textVersion {
            container.applyMarkdownRendering(preservingSelection: true)
            guard container.lastRenderedTextVersion == container.textVersion,
                  let currentHit = codeBlockLanguageHitZone(at: point) else { return false }
            hit = currentHit
        }
        presentCodeLanguagePicker(forOpeningFenceAt: hit.blockOriginID, anchor: hit.zone, current: hit.language)
        return true
    }

    /// The clickable language zone — and its block's opening-fence source
    /// location — under `point`, or nil. The zone lives in the panel chrome so
    /// it does not compete with caret placement on the code text. A block with a
    /// language uses its drawn label rect; an unlabeled block uses a small fixed
    /// bottom-right area so it can still be assigned a language. Indented code
    /// (id -1) and math blocks are skipped.
    func codeBlockLanguageHitZone(at point: NSPoint) -> (zone: NSRect, blockOriginID: Int, language: String?)? {
        let hitRect = NSRect(x: point.x, y: point.y, width: 1, height: 1)
        for panel in codeBlockPanels(in: hitRect) {
            guard let zone = languageZone(in: panel.rect, style: panel.style), zone.contains(point) else { continue }
            return (zone, panel.style.blockOriginID, panel.style.language)
        }
        return nil
    }

    /// The clickable language zone for a code panel, or nil for blocks that
    /// carry no editable fence info string (indented code, math). A labeled
    /// block uses its drawn label rect (padded for easy clicking); an unlabeled
    /// block uses a small fixed bottom-right chrome area.
    func languageZone(in panelRect: NSRect, style: MarkdownCodeBlockBackground) -> NSRect? {
        guard style.blockOriginID >= 0, style.language != "Math" else { return nil }
        let bodyFontSize = CGFloat(markdownContainer?.renderSettings.bodyFontSize ?? 17)
        if let labelFrame = MarkdownCodeLanguageLabelLayout.frame(
            for: style.language,
            in: panelRect,
            bodyFontSize: bodyFontSize
        ) {
            return labelFrame.insetBy(dx: -6, dy: -4)
        }
        let font = MarkdownCodeLanguageLabelLayout.font(bodyFontSize: bodyFontSize)
        let height = font.ascender - font.descender + 8
        let width: CGFloat = 46
        return NSRect(
            x: panelRect.maxX - width - MarkdownCodeLanguageLabelLayout.trailingInset,
            y: panelRect.maxY - MarkdownCodeLanguageLabelLayout.bottomInset - height + 4,
            width: width,
            height: height
        )
    }

    private func presentCodeLanguagePicker(forOpeningFenceAt location: Int, anchor: NSRect, current: String?) {
        guard let container = markdownContainer else { return }
        dismissCodeLanguagePicker()
        let sessionID = container.installedDocumentSessionID
        let textVersion = container.textVersion

        let picker = CodeLanguagePickerView(
            allLanguages: SyntaxHighlightDispatcher.allLanguages,
            popularLanguages: Self.popularCodeLanguages,
            currentLanguage: current,
            onSelect: { [weak self, weak container] language in
                guard let self else { return }
                self.dismissCodeLanguagePicker()
                guard let container, self.markdownContainer === container,
                      container.installedDocumentSessionID == sessionID,
                      container.textVersion == textVersion else { return }
                self.applyPickedCodeLanguage(forOpeningFenceAt: location, language: language)
            },
            onCancel: { [weak self] in
                self?.dismissCodeLanguagePicker()
            }
        )

        let controller = NSViewController()
        controller.view = NSHostingView(rootView: picker)

        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = controller
        // Match the SwiftUI view's intrinsic frame so the popover doesn't clip.
        popover.contentSize = NSSize(width: 232, height: 296)
        codeLanguagePickerPopover = popover
        // Drop the picker down from the bottom-right label; AppKit flips it above
        // when the block sits near the window's bottom edge.
        popover.show(relativeTo: anchor, of: self, preferredEdge: .maxY)
    }

    func dismissCodeLanguagePicker() {
        codeLanguagePickerPopover?.performClose(nil)
        codeLanguagePickerPopover = nil
    }

    func applyPickedCodeLanguage(forOpeningFenceAt location: Int, language: String) {
        guard let edit = MarkdownBlockEditor.setFencedCodeLanguageEdit(
            text: string,
            openingFenceLineLocation: location,
            language: language
        ) else {
            return
        }
        // Editing the label leaves the user's position in the body intact.
        // The structured replacement also restores the selection on undo/redo.
        let fence = edit.replacementRange
        let newLength = edit.replacementString.utf16.count
        let delta = newLength - fence.length
        func mapped(_ offset: Int) -> Int {
            if offset < fence.location { return offset }
            if offset >= NSMaxRange(fence) { return offset + delta }
            return fence.location + min(offset - fence.location, newLength)
        }

        let selection = selectedRange()
        let start = mapped(selection.location)
        let end = mapped(NSMaxRange(selection))
        markdownContainer?.applyStructuredReplacements(
            [(range: fence, replacement: edit.replacementString)],
            selectedRangeAfterEdit: NSRange(location: start, length: end - start),
            actionName: "Set Code Language"
        )
    }
}
