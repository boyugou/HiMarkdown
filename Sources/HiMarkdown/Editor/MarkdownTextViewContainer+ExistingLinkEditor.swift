import AppKit
import SwiftUI

extension MarkdownTextViewContainer {
    func presentExistingLinkEditor(for link: MarkdownExistingLink, selection: NSRange) {
        // A field editor already has its own selection and keyboard commands.
        guard textView.activeTableCellField == nil, textView.window?.isVisible == true else { return }
        textView.dismissLinkEditor()
        let view = makeExistingLinkEditor(for: link, selection: selection)
        let host = NSHostingController(rootView: view)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = host
        popover.contentSize = host.view.fittingSize

        let label = link.span.contentRange
        let start = min(max(selection.location, label.location), NSMaxRange(label) - 1)
        let probe = NSRange(location: start, length: 1)
        textView.layoutManager?.ensureLayout(forCharacterRange: probe)
        let visible = textView.visibleRect
        let glyph = textView.glyphRect(forCharacterRange: probe)
        let anchor = glyph.flatMap { visible.intersects($0) ? $0 : nil }
            ?? NSRect(x: visible.midX, y: visible.midY, width: 1, height: 1)
        textView.linkEditorPopover = popover
        popover.show(relativeTo: anchor, of: textView, preferredEdge: .maxY)
    }

    func makeExistingLinkEditor(for link: MarkdownExistingLink, selection: NSRange) -> ExistingLinkEditorView {
        let sessionID = installedDocumentSessionID
        let version = textVersion
        let label = link.containsLabel(selection) ? selection : link.span.contentRange
        return ExistingLinkEditorView(
            link: link,
            onSave: { [weak self] destination in
                self?.finishLinkEditor(sessionID: sessionID, version: version) { source in
                    link.updatingDestination(to: destination, source: source, selection: label)
                }
            },
            onRemove: { [weak self] in
                self?.finishLinkEditor(sessionID: sessionID, version: version) { source in
                    link.removingMarkup(source: source, selection: label)
                }
            },
            onCancel: { [weak self] in self?.textView.dismissLinkEditor() }
        )
    }

    private func finishLinkEditor(sessionID: UUID?, version: Int, edit: (NSString) -> MarkdownInlineEdit?) {
        guard installedDocumentSessionID == sessionID, textVersion == version, textView.isEditable else { return }
        textView.dismissLinkEditor()
        textView.window?.makeFirstResponder(textView)
        textView.commitInputMethodComposition()
        guard installedDocumentSessionID == sessionID, textVersion == version else { return }
        if let change = edit(textView.string as NSString) {
            applyStructuredReplacements(
                [(change.replacementRange, change.replacementString)],
                selectedRangeAfterEdit: change.selectedRangeAfterEdit, actionName: "Link"
            )
        }
    }
}

extension MarkdownTextView {
    func dismissLinkEditor() {
        let popover = linkEditorPopover
        linkEditorPopover = nil
        popover?.performClose(nil)
    }
}
