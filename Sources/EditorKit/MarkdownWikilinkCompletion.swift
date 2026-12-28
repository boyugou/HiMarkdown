import Foundation
import MarkdownCore

/// The names that are offered while somebody writes a link by name. Each editor has one
/// and draws the list; this decides when there is a list, what is in it and what a
/// chosen name changes in the text.
@MainActor
public final class MarkdownWikilinkCompletion {
    /// The documents that a link can name, seen from the document that is written.
    public struct Names: Sendable {
        let search: MarkdownWikilinkSearch
        let directory: [String]
        let document: [String]?
        let recent: [[String]]

        /// `directory` has the names on the way from the folder to the document's folder.
        public init(
            search: MarkdownWikilinkSearch, directory: [String], document: [String]?, recent: [[String]] = []
        ) {
            (self.search, self.directory, self.document, self.recent) = (search, directory, document, recent)
        }
    }

    public private(set) var suggestions: [MarkdownWikilinkSuggestion] = []
    public private(set) var selection = 0
    /// What is written of the name, to mark it in the list.
    public var query: String { draft?.query ?? "" }
    /// Whether a link is being written, also when no name matches.
    public var isActive: Bool { draft != nil }
    /// Where the name starts in the text. The list stands there.
    public var location: Int? { suggestions.isEmpty ? nil : draft?.location }

    /// The list, its selection or its place has changed.
    public var onChange: () -> Void = {}
    /// Reading a folder can take a while. The list appears when it is known.
    public var loadNames: () async -> Names? = { nil }
    /// The text of another page, for its headings.
    public var loadText: ([String]) async -> String? = { _ in nil }

    private var source: NSString = ""
    private var caret = 0
    private var draft: MarkdownWikilinkDraft?
    /// The link whose list was closed with Escape. It stays closed there.
    private var dismissed: Int?
    private var names: Names?
    private var headings: (page: [String]?, document: ParsedMarkdown)?
    private var loading: Task<Void, Never>?
    /// The page whose headings are being read.
    private var loadingPage: [String]?

    public init() {}

    /// Call this after each change of the text or the caret. Only writing opens the list;
    /// a click into a link does not.
    /// `source` can be the text that the editor goes on changing.
    public func update(source: NSString, caret: Int, isWriting: Bool) {
        guard draft != nil || dismissed != nil || isWriting else { return }
        guard let found = MarkdownWikilinkDraft(in: source, caret: caret) else {
            dismissed = nil
            return close()
        }
        if found.location != dismissed { dismissed = nil }
        guard dismissed == nil, draft != nil || isWriting else { return }
        self.source = source.copy() as? NSString ?? ""
        self.caret = caret
        if draft == nil { load() }
        draft = found
        refresh()
    }

    public func close() {
        guard draft != nil else { return }
        draft = nil
        loading?.cancel()
        loading = nil
        loadingPage = nil
        headings = nil
        show([])
    }

    /// Closes the list for the link that is being written.
    public func dismiss() {
        dismissed = draft?.location
        close()
    }

    /// Another document is in the editor.
    public func reset() {
        close()
        dismissed = nil
        names = nil
    }

    public func moveSelection(by step: Int) {
        guard !suggestions.isEmpty else { return }
        selection = (selection + step + suggestions.count) % suggestions.count
        onChange()
    }

    /// The change that writes a name into the text and closes its link.
    public func edit(choosing index: Int? = nil) -> MarkdownInlineEdit? {
        let index = index ?? selection
        guard let draft, suggestions.indices.contains(index) else { return nil }
        return draft.edit(choosing: suggestions[index].text)
    }

    private func load() {
        loading = Task { [weak self] in
            guard let names = await self?.loadNames(), !Task.isCancelled else { return }
            self?.names = names
            self?.refresh()
        }
    }

    private func refresh() {
        guard let draft else { return }
        guard let page = draft.page else { return offerPages(for: draft.query) }
        if page.isEmpty {
            if headings?.page != nil || headings == nil { headings = (nil, MarkdownParser().parse(source as String)) }
            return offerHeadings()
        }
        guard let names else { return show([]) }
        guard let link = MarkdownWikilink(target: page),
              let path = names.search.page(for: link, from: names.directory) else {
            // `[[C#` is the start of a name.
            let whole = draft.asPage(in: source, caret: caret)
            self.draft = whole
            return offerPages(for: whole.query)
        }
        if let headings, headings.page == path { return offerHeadings() }
        show([])
        guard loadingPage != path else { return }
        loadingPage = path
        loading?.cancel()
        loading = Task { [weak self] in
            guard let text = await self?.loadText(path), !Task.isCancelled else { return }
            let document = await Task.detached { MarkdownParser().parse(text) }.value
            guard let self, !Task.isCancelled else { return }
            headings = (path, document)
            loadingPage = nil
            if self.draft?.page != nil { offerHeadings() }
        }
    }

    private func offerPages(for query: String) {
        guard let names else { return show([]) }
        show(names.search.suggestions(
            for: query, from: names.directory, excluding: names.document, recent: names.recent
        ))
    }

    private func offerHeadings() {
        guard let draft, let headings else { return }
        show(MarkdownWikilinkSearch.headings(in: headings.document, matching: draft.query))
    }

    private func show(_ new: [MarkdownWikilinkSuggestion]) {
        if new != suggestions { selection = 0 }
        guard !new.isEmpty || !suggestions.isEmpty else { return }
        suggestions = new
        onChange()
    }
}
