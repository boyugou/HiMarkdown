import Foundation
import PlatformKit
import SwiftUI

/// Collapsible right-side inspector listing the document's headings (H1-H6).
///
/// Items are derived from `text` via `MarkdownOutline.items(for:)`. Tapping a
/// row posts `.scrollToHiMarkdownRange` with the heading's source range so the
/// editor can scroll to and select that heading.
struct OutlineSidebarView: View {
    private static let outlineRefreshDelay: TimeInterval = 0.08

    let text: String
    /// Anchors the outline's row typography to the editor's body font size,
    /// so when the user zooms the editor (⌘+/⌘-) the outline scales too.
    /// Default keeps the outline at a comfortable reading size when the
    /// caller doesn't have access to the preference (e.g., previews).
    var baseFontSize: Double = EditorPreferences.defaultFontSize

    /// Latest caret location reported by the editor via
    /// `.hiMarkdownSelectionDidChange`, held in a reference box so that recording
    /// it does NOT invalidate the view body. Writing it to `@State` would re-run
    /// `body` on every caret move (each keystroke and arrow press), rebuilding
    /// every visible row even when the active heading did not change. The active
    /// row is derived from this and published only through `activeItemID`.
    private final class CaretTracker { var location = 0 }
    @State private var caret = CaretTracker()
    /// Window filter for the app-global selection notification; see
    /// `HostingWindowBox`.
    @StateObject private var hostingWindow = HostingWindowBox()
    /// Stable id of the heading containing the caret. Assigned only when it
    /// actually changes, so caret moves within one section cost nothing; only
    /// crossing a heading boundary re-evaluates the body.
    @State private var activeItemID: MarkdownOutlineItem.ID?
    /// Cached outline items. SwiftUI re-evaluates the view body on every
    /// parent re-render (scroll, selection move, focus change) — recomputing
    /// the outline on each evaluation runs an O(n) scan over the document and
    /// froze the editor on 34 KB docs. We refresh only via `.onChange(of:
    /// text)` so scroll/selection re-renders are O(0).
    @State private var items: [MarkdownOutlineItem] = []
    /// Filtered view of `items` for the current `filterQuery`, cached so the
    /// O(headings) filter runs only when items or the query change — not on every
    /// body evaluation (the computed-property form re-filtered on each pass and
    /// was evaluated twice per pass: once for the active lookup, once for the list).
    @State private var filteredItems: [MarkdownOutlineItem] = []
    /// Text typed into the outline filter field; narrows the listed headings.
    @State private var filterQuery: String = ""
    /// When on, each row is prefixed with a computed hierarchical section
    /// number. Toggled from the outline row's context menu.
    @AppStorage(EditorPreferences.outlineSectionNumberingKey)
    private var showSectionNumbers = EditorPreferences.defaultOutlineSectionNumbering
    /// Cached section numbers keyed by stable outline id. Updated only when the
    /// outline or numbering preference changes, not during hover/selection body
    /// refreshes.
    @State private var sectionNumbersByID: [MarkdownOutlineItem.ID: String] = [:]
    /// Cached move availability keyed by stable outline id. Computing it from
    /// the outline once avoids context-menu layout work for every visible row.
    @State private var moveAvailabilityByID: [MarkdownOutlineItem.ID: MarkdownOutlineMoveAvailability] = [:]
    /// One-shot guard for user-initiated outline clicks. The clicked row is
    /// already visible; when the editor posts the resulting selection change
    /// back to the outline, auto-centering that same row just adds avoidable
    /// SwiftUI scroll/layout work to the click path.
    @State private var suppressNextActiveScrollID: MarkdownOutlineItem.ID?
    /// Coalesces document-text changes before rescanning headings. The editor
    /// binding updates on every keystroke; extracting the outline immediately
    /// on each update makes typing in long documents pay an O(document) scan
    /// even when no heading changed.
    @State private var pendingOutlineRefresh: DispatchWorkItem?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            filterField
            Divider()
            content
        }
        // Fill the inspector column; the column's own width range is set by
        // `.inspectorColumnWidth` at the host site, so this view should not also
        // constrain its width or it would fight the system column sizing.
        .frame(maxWidth: .infinity)
        .background(HostingWindowReader(box: hostingWindow))
        .onReceive(NotificationCenter.default.publisher(for: .hiMarkdownSelectionDidChange)) { notification in
            // Filter by window: without it a second window's outline derived
            // its active heading from the first window's caret offset.
            guard hostingWindow.isFromHostedWindow(notification),
                  let location = (notification.userInfo?[SelectionNotificationKey.location] as? NSNumber)?.intValue
            else { return }
            // Record the caret without touching @State, then publish the active
            // row only if it changed — so caret moves within one section don't
            // re-render the outline.
            caret.location = location
            updateActiveItem()
        }
        .onAppear { refreshOutlineItems(from: text) }
        .onChange(of: text) { _, newText in
            scheduleOutlineRefresh(from: newText)
        }
        .onChange(of: filterQuery) {
            refreshFilteredItems()
        }
        .onChange(of: showSectionNumbers) {
            refreshOutlineDerivedCaches(for: items)
        }
        .onDisappear {
            pendingOutlineRefresh?.cancel()
            pendingOutlineRefresh = nil
        }
    }

    private var header: some View {
        // A left-aligned title with a leading glyph reads as a finished native
        // inspector header. No trailing heading count — the raw number carried no
        // useful meaning to the reader and only added visual noise.
        HStack(spacing: Spacing.small) {
            Image(systemName: "list.bullet.indent")
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(L("Outline"))
                .font(.callout)
                .fontWeight(.semibold)
            Spacer(minLength: 8)
        }
        .padding(.horizontal, Spacing.xLarge)
        .frame(height: OutlineSidebarPresentation.headerHeight)
        .background(.bar)
    }

    @ViewBuilder
    private var content: some View {
        if items.isEmpty {
            emptyState
        } else {
            outlineList
        }
    }

    private var filterField: some View {
        HStack(spacing: Spacing.small) {
            Image(systemName: "line.3.horizontal.decrease.circle")
                .foregroundStyle(.secondary)
                .font(.caption)
                .accessibilityHidden(true)
            TextField(L("Filter headings"), text: $filterQuery)
                .textFieldStyle(.plain)
                .font(.callout)
                // Return jumps to the top match (type-to-find flow); Escape
                // clears the filter when it has text.
                .onSubmit {
                    if let first = filteredItems.first {
                        NotificationCenter.default.post(
                            name: .scrollToHiMarkdownRange,
                            object: NSValue(range: first.sourceRange)
                        )
                    }
                }
                .onKeyPress(.escape) {
                    guard !filterQuery.isEmpty else { return .ignored }
                    filterQuery = ""
                    return .handled
                }
            if !filterQuery.isEmpty {
                Button { filterQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(.caption)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Clear filter"))
            }
        }
        .padding(.horizontal, Spacing.medium)
        .frame(height: OutlineSidebarPresentation.filterFieldHeight)
        .background {
            RoundedRectangle(cornerRadius: OutlineSidebarPresentation.filterFieldCornerRadius, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.82))
        }
        .overlay {
            RoundedRectangle(cornerRadius: OutlineSidebarPresentation.filterFieldCornerRadius, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 1)
        }
        .padding(.horizontal, OutlineSidebarPresentation.rowHorizontalPadding)
        .padding(.vertical, OutlineSidebarPresentation.filterVerticalPadding)
        .background(.bar)
    }

    @ViewBuilder
    private var outlineList: some View {
        if filteredItems.isEmpty {
            placeholder(icon: "magnifyingglass", title: L("No matching headings"))
        } else {
            let active = activeItemID
            let numbers = sectionNumbersByID
            let moveAvailability = moveAvailabilityByID
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredItems) { item in
                            OutlineSidebarRowView(
                                item: item,
                                isActive: item.id == active,
                                number: numbers[item.id],
                                moveAvailability: moveAvailability[item.id],
                                filterQuery: filterQuery,
                                baseFontSize: baseFontSize,
                                showSectionNumbers: $showSectionNumbers,
                                onSelect: {
                                    suppressNextActiveScrollID = item.id
                                    NotificationCenter.default.post(
                                        name: .scrollToHiMarkdownRange,
                                        object: NSValue(range: item.sourceRange)
                                    )
                                },
                                onMove: { up in
                                    moveSection(item, up: up)
                                }
                            )
                            .equatable()
                            .id(item.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.vertical, Spacing.medium)
                }
                // Keep the active heading visible as the caret moves through a
                // long document; fires only when the active item changes (not
                // on every keystroke), so the outline doesn't jitter while typing.
                .onChange(of: active) { _, newActive in
                    guard let newActive else { return }
                    if suppressNextActiveScrollID == newActive {
                        suppressNextActiveScrollID = nil
                        return
                    }
                    suppressNextActiveScrollID = nil
                    proxy.scrollTo(newActive, anchor: .center)
                }
            }
        }
    }

    private func moveSection(_ item: MarkdownOutlineItem, up: Bool) {
        guard let window = hostingWindow.window else { return }
        NotificationCenter.default.post(
            name: up ? .moveHiMarkdownSectionUp : .moveHiMarkdownSectionDown,
            object: window,
            userInfo: [OutlineMoveNotificationKey.heading: item]
        )
    }

    private func refreshOutlineItems(from text: String) {
        pendingOutlineRefresh?.cancel()
        pendingOutlineRefresh = nil
        let refreshedItems = MarkdownOutline.items(for: text)
        items = refreshedItems
        refreshOutlineDerivedCaches(for: refreshedItems)
        refreshFilteredItems()
    }

    private func scheduleOutlineRefresh(from text: String) {
        pendingOutlineRefresh?.cancel()
        let work = DispatchWorkItem {
            refreshOutlineItems(from: text)
        }
        pendingOutlineRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.outlineRefreshDelay, execute: work)
    }

    /// Recomputes the cached filtered list (and the active row, which depends on
    /// it) when the items or filter query change.
    private func refreshFilteredItems() {
        filteredItems = MarkdownOutline.filter(items, query: filterQuery)
        updateActiveItem()
    }

    /// Derives the active heading id from the recorded caret and publishes it
    /// only when it changes, so unrelated caret moves don't re-render the body.
    private func updateActiveItem() {
        let index = MarkdownOutlineActiveItem.activeItemIndex(items: filteredItems, caretLocation: caret.location)
        let id = index.flatMap { filteredItems.indices.contains($0) ? filteredItems[$0].id : nil }
        if id != activeItemID {
            activeItemID = id
        }
    }

    private func refreshOutlineDerivedCaches(for items: [MarkdownOutlineItem]) {
        if showSectionNumbers {
            let numbers = MarkdownOutline.sectionNumbers(for: items)
            sectionNumbersByID = Dictionary(uniqueKeysWithValues: zip(items.map(\.id), numbers))
        } else {
            sectionNumbersByID = [:]
        }
        moveAvailabilityByID = MarkdownOutlineReorder.moveAvailability(for: items)
    }

    private var emptyState: some View {
        placeholder(icon: "list.bullet.indent", title: L("No headings yet"))
    }

    /// Shared centered icon + caption used for both the no-headings and
    /// no-filter-match states, so the two read as one finished, consistent
    /// placeholder rather than diverging ad-hoc layouts.
    private func placeholder(icon: String, title: String) -> some View {
        VStack(spacing: Spacing.small) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

#Preview {
    OutlineSidebarView(text: "# One\n\n## Two\n\n### Three\n")
}
