import PlatformKit
import SwiftUI

/// The Find in Folder palette (⌘⇧F): searches the contents of the workspace
/// folder's files. The query runs on submit (Return); results group by file
/// with the matching line and its line number, the match highlighted. Clicking
/// a result opens the file and scrolls to the hit. Escape dismisses.
struct FindInFolderView: View {
    /// Runs the content search for `query` under `options` off the main actor,
    /// reading files under the folder's security scope. Awaited so the palette
    /// can show a "Searching…" state while the read runs.
    let search: (String, WorkspaceSearchOptions) async -> [WorkspaceSearchFileResult]
    let workspaceRoot: URL?
    let onOpenMatch: (WorkspaceSearchMatch) -> Void
    let onCancel: () -> Void
    /// Pre-filled query that runs immediately on appear (e.g. a ⌘-clicked
    /// `#hashtag`). Empty for a normal Find in Folder invocation.
    var initialQuery: String = ""

    @State private var query = ""
    @State private var options = WorkspaceSearchOptions.default
    @State private var searchPresentation = WorkspaceSearchPresentation.idle
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedIndex = 0
    @FocusState private var fieldFocused: Bool

    private var currentRequest: WorkspaceSearchRequest {
        WorkspaceSearchRequest(query: query, options: options)
    }

    private var currentPresentation: WorkspaceSearchPresentation {
        searchPresentation.forRequest(currentRequest)
    }

    private var results: [WorkspaceSearchFileResult] {
        if case .finished(_, let matches) = currentPresentation { return matches }
        return []
    }

    /// Every match across every file, flattened in display order, so ↑/↓ can move
    /// a single selection across file-section boundaries and Return can open it.
    private var flatMatches: [WorkspaceSearchMatch] {
        results.flatMap(\.matches)
    }

    /// `selectedIndex` clamped to the current matches.
    private var selection: Int {
        flatMatches.isEmpty ? 0 : min(max(0, selectedIndex), flatMatches.count - 1)
    }

    private var selectedMatchID: WorkspaceSearchMatch.ID? {
        flatMatches.indices.contains(selection) ? flatMatches[selection].id : nil
    }

    /// True when the regex toggle is on but the field holds a malformed pattern,
    /// so the palette can say so instead of silently showing no matches.
    private var queryIsInvalidRegex: Bool {
        !query.isEmpty && options.regex && !WorkspaceSearch.isValidQuery(query, options: options)
    }

    private var matchCount: Int { results.reduce(0) { $0 + $1.matches.count } }

    /// The result-count summary, e.g. "3 matches in 2 files", assembled from
    /// separately pluralized match and file clauses so each can translate.
    private var countSummary: String {
        let matchClause = String(
            format: L(matchCount == 1 ? "%d match" : "%d matches"),
            matchCount
        )
        let fileClause = String(
            format: L(results.count == 1 ? "%d file" : "%d files"),
            results.count
        )
        return String(format: L("%@ in %@"), matchClause, fileClause)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Spacing.medium) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(L("Find in Folder"), text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($fieldFocused)
                    .onSubmit(handleSubmit)
                optionToggles
            }
            .padding(.horizontal, Spacing.xLarge)
            .padding(.vertical, Spacing.large)

            Divider()
            content
        }
        .frame(width: 600, height: 460)
        .onAppear {
            fieldFocused = true
            if !initialQuery.isEmpty, query.isEmpty {
                query = initialQuery
                runSearch(initialQuery)
            }
        }
        // A second Cmd-clicked hashtag while the sheet is already up arrives
        // as a changed initialQuery, not a fresh onAppear: adopt and run it.
        .onChange(of: initialQuery) { _, newQuery in
            guard !newQuery.isEmpty, newQuery != query else { return }
            query = newQuery
            runSearch(newQuery)
        }
        .onChange(of: query) {
            guard searchPresentation.request != currentRequest else { return }
            searchTask?.cancel()
            searchPresentation = .idle
            selectedIndex = 0
        }
        .onChange(of: options) {
            // Re-run with the new precision the moment a toggle flips, so the
            // results stay in sync with the visible toggle state.
            runSearch(query)
        }
        .onDisappear { searchTask?.cancel() }
        .onKeyPress(.downArrow) { moveSelection(1); return .handled }
        .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
        .onExitCommand(perform: onCancel)
    }

    /// Return opens the highlighted match when the results are current; otherwise
    /// (the query was edited since the last search, or nothing has run yet) it
    /// runs the search.
    private func handleSubmit() {
        if !flatMatches.isEmpty {
            openSelected()
        } else if case .searching = currentPresentation {
            return
        } else {
            runSearch(query)
        }
    }

    private func moveSelection(_ delta: Int) {
        guard !flatMatches.isEmpty else { return }
        selectedIndex = min(max(0, selection + delta), flatMatches.count - 1)
    }

    private func openSelected() {
        guard flatMatches.indices.contains(selection) else { return }
        openMatch(flatMatches[selection])
    }

    private func openMatch(_ match: WorkspaceSearchMatch) {
        // A click can be delivered while SwiftUI is removing the old rows.
        guard flatMatches.contains(where: { $0.id == match.id }) else { return }
        onOpenMatch(match)
    }

    /// Case-sensitive / whole-word / regular-expression toggles. The glyphs are
    /// the conventional field-search shorthand; tooltips carry the localized name.
    private var optionToggles: some View {
        HStack(spacing: Spacing.xSmall) {
            optionToggle("Aa", isOn: $options.caseSensitive, help: L("Case Sensitive"))
            optionToggle("W", isOn: $options.wholeWord, help: L("Whole Word"))
            optionToggle(".*", isOn: $options.regex, help: L("Regular Expression"))
        }
    }

    private func optionToggle(_ glyph: String, isOn: Binding<Bool>, help: String) -> some View {
        Button { isOn.wrappedValue.toggle() } label: {
            Text(glyph)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .frame(width: 24, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: CornerRadius.control)
                        .fill(isOn.wrappedValue ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.12))
                )
                .foregroundStyle(isOn.wrappedValue ? Color.white : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(Text(help))
        .accessibilityAddTraits(isOn.wrappedValue ? [.isSelected, .isButton] : .isButton)
    }

    /// Runs the (async, off-main) search for `query`, showing a "Searching…"
    /// state while it runs. A new submit cancels any in-flight search so a slow
    /// read of a large folder cannot land stale results after a newer query.
    private func runSearch(_ query: String) {
        searchTask?.cancel()
        selectedIndex = 0
        let request = WorkspaceSearchRequest(query: query, options: options)
        guard WorkspaceSearch.isValidQuery(request.query, options: request.options) else {
            searchPresentation = .idle
            return
        }
        searchPresentation = .searching(request)
        searchTask = Task {
            let found = await search(request.query, request.options)
            guard !Task.isCancelled, request == currentRequest else { return }
            searchPresentation = .finished(request, found)
        }
    }

    @ViewBuilder
    private var content: some View {
        if queryIsInvalidRegex {
            placeholder(L("Invalid regular expression."))
        } else if case .searching = currentPresentation {
            searchingPlaceholder
        } else if case .idle = currentPresentation {
            placeholder(L("Type a query and press Return to search the folder's files."))
        } else if results.isEmpty {
            placeholder(L("No matches."))
        } else {
            HStack {
                Text(countSummary)
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, Spacing.xLarge).padding(.vertical, Spacing.small)

            ScrollViewReader { proxy in
                List {
                    ForEach(results) { fileResult in
                        let path = WorkspaceFolderTree.displayPath(
                            for: fileResult.fileURL,
                            workspaceRoot: workspaceRoot
                        )
                        Section {
                            ForEach(fileResult.matches) { match in
                                Button { openMatch(match) } label: {
                                    matchRow(match, isSelected: match.id == selectedMatchID)
                                }
                                .buttonStyle(.plain)
                                .id(match.id)
                            }
                        } header: {
                            Text(path)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                                .help(path)
                        }
                    }
                }
                .listStyle(.sidebar)
                .onChange(of: selection) { _, sel in
                    if flatMatches.indices.contains(sel) { proxy.scrollTo(flatMatches[sel].id) }
                }
            }
        }
    }

    private var searchingPlaceholder: some View {
        VStack(spacing: Spacing.medium) {
            ProgressView()
                .controlSize(.small)
            Text(L("Searching…"))
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func matchRow(_ match: WorkspaceSearchMatch, isSelected: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Text("\(match.lineNumber)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 28, alignment: .trailing)
            Text(highlighted(match))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
        }
        .contentShape(Rectangle())
        .padding(.vertical, Spacing.xxSmall)
        .padding(.horizontal, Spacing.xSmall)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.control)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
        )
    }

    /// The matched line with the hit range emphasized.
    private func highlighted(_ match: WorkspaceSearchMatch) -> AttributedString {
        var attributed = AttributedString(match.lineText)
        if let swiftRange = Range(match.range, in: match.lineText),
           let attrRange = Range(swiftRange, in: attributed) {
            attributed[attrRange].foregroundColor = .accentColor
            attributed[attrRange].font = .body.bold()
        }
        return attributed
    }
}
