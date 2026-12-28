import EditorKit
import MarkdownCore
import UIKit

/// Link activation for the iOS editor: while the text view is NOT being
/// edited (no keyboard), a tap on a link opens it — URLs through the system,
/// notes in the app, heading anchors and footnote references as in-document
/// jumps, and `[[Page]]` opens the note of that name. While
/// editing, taps place the caret as normal, so following a link never
/// fights cursor placement. Hashtags stay inert.
extension MarkdownEditorController {
    /// The open document's file URL, for resolving relative link targets.
    var documentURL: URL? {
        get { linkDocumentURL }
        set { linkDocumentURL = newValue }
    }

    /// Resolves and performs the link action at a character index. Returns
    /// false when the location is not an activatable link.
    @discardableResult
    func openLink(atCharacterIndex location: Int) -> Bool {
        let source = textView.textStorage.string
        let document = parsedDocument(for: source)

        if let target = MarkdownFootnoteNavigation.counterpartLocation(
            in: document, source: source, characterLocation: location
        ) {
            jump(to: target)
            return true
        }

        guard let action = linkAction(at: location, in: document) else { return false }
        action()
        return true
    }

    private func linkAction(
        at location: Int, in document: ParsedMarkdown, nestedLinks: [MarkdownSpan]? = nil
    ) -> (() -> Void)? {
        if let destination = MarkdownLinkActivationResolver.destination(
            in: document, characterLocation: location, nestedLinks: nestedLinks
        ) {
            return linkAction(for: destination, in: document)
        }
        guard let link = MarkdownWikilink(in: document, at: location, nestedLinks: nestedLinks) else { return nil }
        if link.path.isEmpty { return link.heading.flatMap { headingAction(for: $0, in: document) } }
        guard linkDocumentURL != nil, let onFollowWikilink else { return nil }
        return { onFollowWikilink(link) }
    }

    private func headingAction(for fragment: String, in document: ParsedMarkdown) -> (() -> Void)? {
        guard let location = MarkdownHeadingAnchor.headingLocation(
            forDestination: fragment, in: document, source: document.source
        ) else { return nil }
        return { [weak self] in self?.jump(to: location) }
    }

    /// What following a link does, or nil when nothing here can follow it.
    private func linkAction(for destination: String, in document: ParsedMarkdown) -> (() -> Void)? {
        switch MarkdownLinkActivationResolver.target(forDestination: destination, documentURL: linkDocumentURL) {
        case .heading(let fragment):
            return headingAction(for: fragment, in: document)
        case .localFile(let url, let heading):
            guard canOpenLinkedDocument?(url) == true else { return nil }
            return { [weak self] in self?.onOpenLinkedDocument?(url, heading) }
        case .external(let url):
            return { UIApplication.shared.open(url) }
        case nil:
            return nil
        }
    }

    /// Whether a tap at `point` lands on an activatable link while the view
    /// is not being edited — the gesture gate for link taps. Runs on EVERY
    /// touch (the recognizer's shouldReceive), so it scans the memoized parse's
    /// spans plus the by-source-memoized nested link spans (links inside
    /// emphasis, which containment dedup drops from the primary list but the
    /// resolver still opens) — never a fresh per-touch parse. It also verifies
    /// the tap is OPENABLE (anchor target exists, scheme supported): a consumed
    /// tap that then opened nothing would swallow caret placement.
    func linkTapTarget(at point: CGPoint) -> Int? {
        guard !textView.isFirstResponder else { return nil }
        guard let index = characterIndex(at: point) else { return nil }
        let source = textView.textStorage.string
        let parsed = parseCache.resolve(source)
        let document = parsed.document

        func spanCovers(_ span: MarkdownSpan) -> Bool {
            NSLocationInRange(index, span.contentRange.length > 0 ? span.contentRange : span.sourceRange)
        }
        guard document.spans.contains(where: { span in
            switch span.kind {
            case .link, .footnoteReference, .wikilink:
                return spanCovers(span)
            default:
                return false
            }
        }) || parsed.nestedLinks.contains(where: { span in
            switch span.kind {
            case .link, .wikilink: return spanCovers(span)
            default: return false
            }
        })
            || MarkdownFootnoteNavigation
            .counterpartLocation(in: document, source: source, characterLocation: index) != nil else {
            return nil
        }

        if MarkdownFootnoteNavigation
            .counterpartLocation(in: document, source: source, characterLocation: index) != nil {
            return index
        }
        return linkAction(at: index, in: document, nestedLinks: parsed.nestedLinks) == nil ? nil : index
    }

    /// The Link command: asks for a new link, or for the address of the link at the caret.
    func editLink() {
        if textView.markedTextRange != nil { textView.unmarkText() }
        guard allowsFormat(.link), allowsLinkCommand(), let link = MarkdownNewLink(
            source: textView.textStorage.string as NSString, selection: textView.selectedRange
        ) else { return }
        onRequestNewLink?(link)
    }

    /// Adds the link from the host's form. The document can change while the form is open.
    func insertLink(_ link: MarkdownNewLink) {
        guard let edit = link.edit(
            in: textView.textStorage.string as NSString, syntaxOptions: syntaxOptions
        ) else { return }
        apply(edit)
        Haptics.created()
    }

    /// Inside a link, the Link command edits its address. Adding a second pair
    /// of brackets or dropping the address would both lose what was written.
    func allowsLinkCommand() -> Bool {
        let selection = textView.selectedRange
        let source = textView.textStorage.string as NSString
        let parsed = parseCache.current()
        guard MarkdownInlineCodeEdit.allowsProseFormatting(selection, across: parsed.document.spans) else {
            return false
        }
        let links = (parsed.document.spans + parsed.nestedLinks).filter {
            if case .link = $0.kind { return true }
            return false
        }
        if let link = MarkdownExistingLink.enclosing(selection, in: source, spans: links, includesMarkup: true) {
            onRequestLinkEdit?(link)
            return false
        }
        return !links.contains {
            let overlap = NSIntersectionRange($0.sourceRange, selection)
            return overlap.length > 0 && overlap != $0.sourceRange
        }
    }

    /// Applies the host's link form. The document can change while it is open,
    /// so the link must still be where it was found.
    func updateLink(_ link: MarkdownExistingLink, destination: String?) {
        let source = textView.textStorage.string as NSString
        let parsed = parseCache.current()
        guard (parsed.document.spans + parsed.nestedLinks).contains(link.span) else { return }
        let caret = textView.selectedRange
        let selection = link.containsLabel(caret) ? caret : link.span.contentRange
        let edit = destination.map { link.updatingDestination(to: $0, source: source, selection: selection) }
            ?? link.removingMarkup(source: source, selection: selection)
        if let edit { apply(edit) }
    }

    /// Inserts a `[title](destination)` link at `location` (a source offset), used
    /// by the editor's drag-and-drop path when a web URL is dropped. The title is
    /// inserted first so the shared `MarkdownInlineEditor.linkEdit` wrap can run
    /// over it — the same edit the ⌘K / toolbar Link command produces — leaving
    /// the caret after the inserted link. Returns false when `location` is out of
    /// range or the wrap can't be formed (e.g. an empty title).
    @discardableResult
    func insertLink(title: String, destination: String, at location: Int) -> Bool {
        let length = (textView.textStorage.string as NSString).length
        guard location >= 0, location <= length, !title.isEmpty else { return false }
        // Insert the title text at the drop point, then wrap that inserted run in
        // a link to the destination — one visible edit for the user to undo.
        let titleRange = NSRange(location: location, length: 0)
        apply(
            replacementRange: titleRange,
            replacementString: title,
            selectedAfter: NSRange(location: location, length: (title as NSString).length)
        )
        let selectedTitleRange = NSRange(location: location, length: (title as NSString).length)
        guard let edit = MarkdownInlineEditor.linkEdit(
            text: textView.textStorage.string,
            selectedRange: selectedTitleRange,
            destination: destination
        ) else { return false }
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: edit.selectedRangeAfterEdit
        )
        return true
    }

    private func characterIndex(at point: CGPoint) -> Int? {
        let container = textView.textContainer
        let layoutManager = textView.layoutManager
        let containerPoint = CGPoint(
            x: point.x - textView.textContainerInset.left,
            y: point.y - textView.textContainerInset.top
        )
        var fraction: CGFloat = 0
        let index = layoutManager.characterIndex(
            for: containerPoint, in: container, fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        guard index < (textView.textStorage.string as NSString).length else { return nil }
        // A tap past the line's last glyph resolves to that trailing
        // character with fraction 1: empty space right of a footnote-
        // definition line must place the caret, not navigate.
        guard fraction < 1 else { return nil }
        return index
    }

    private func jump(to location: Int) {
        let target = NSRange(location: location, length: 0)
        textView.selectedRange = target
        textView.scrollRangeToVisible(target)
        applyRendering(preservingSelection: true)
    }

    /// Scrolls to the heading a tapped `[toc]` row points at, without moving the
    /// caret. After an edit, refresh the painted offsets before navigating.
    func scrollToTableOfContentsHeading(at point: CGPoint) -> Bool {
        guard !textView.textStorage.editedMask.contains(.editedCharacters),
              let hit = textView.tableOfContentsRow(at: point) else { return false }
        var location = hit.row.entry.sourceLocation
        if !hasCurrentRenderedSource {
            applyRendering(preservingSelection: true)
            guard hasCurrentRenderedSource else { return true }
            textView.layoutManager.ensureLayout(forCharacterRange: hit.carrierRange)
            guard let current = textView.tableOfContentsRow(at: point) else { return true }
            location = current.row.entry.sourceLocation
        }
        scrollToSourceLocation(commitActiveCellEditor(preservingLocation: location))
        return true
    }
}
