import PlatformKit
import SwiftUI

/// The Quick Open palette (⌘⇧P): a search field over the workspace folder's
/// files, ranked by `WorkspaceQuickOpen`. ↑/↓ move the selection, Return opens
/// the selected result, clicking a row opens that file, and Escape dismisses.
struct QuickOpenView: View {
    let files: [WorkspaceFileNode]
    let workspaceRoot: URL?
    let recentURLs: [URL]
    let onOpen: (URL) -> Void
    let onCancel: () -> Void

    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var fieldFocused: Bool

    /// Ranked results, capped so a huge folder stays responsive.
    private var results: [WorkspaceFileNode] {
        Array(sections.flatMap(\.files).prefix(50))
    }

    private var sections: [WorkspaceQuickOpen.Section] {
        var remaining = 50
        return WorkspaceQuickOpen.sections(files: files, query: query, recentURLs: recentURLs).compactMap { section in
            guard remaining > 0 else { return nil }
            let visible = Array(section.files.prefix(remaining))
            remaining -= visible.count
            return visible.isEmpty ? nil : WorkspaceQuickOpen.Section(kind: section.kind, files: visible)
        }
    }

    /// `selectedIndex` clamped to the current results (which shrink as the query
    /// narrows), so highlighting and Return always target a valid row.
    private var selection: Int {
        results.isEmpty ? 0 : min(max(0, selectedIndex), results.count - 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField(L("Open Quickly"), text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .padding(.horizontal, Spacing.xLarge)
                .padding(.vertical, Spacing.large)
                .focused($fieldFocused)
                .onSubmit(openSelected)

            Divider()

            if results.isEmpty {
                Text(query.isEmpty ? L("No files in this folder.") : L("No matches."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(sections) { section in
                            Section {
                                ForEach(section.files) { node in
                                    Button { onOpen(node.url) } label: {
                                        row(
                                            for: node,
                                            isSelected: results.indices.contains(selection) && results[selection]
                                                .id == node.id
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .listRowSeparator(.hidden)
                                    .id(node.id)
                                }
                            } header: {
                                Text(L(section.kind.titleKey))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, Spacing.medium)
                            }
                            .listSectionSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                    .onChange(of: selection) { _, sel in
                        if results.indices.contains(sel) { proxy.scrollTo(results[sel].id) }
                    }
                }
            }
        }
        .frame(width: 540, height: 420)
        .onAppear { fieldFocused = true }
        .onChange(of: query) { _, _ in selectedIndex = 0 }
        .onKeyPress(.downArrow) { moveSelection(1); return .handled }
        .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
        .onExitCommand(perform: onCancel)
    }

    private func moveSelection(_ delta: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = min(max(0, selection + delta), results.count - 1)
    }

    private func openSelected() {
        guard results.indices.contains(selection) else { return }
        onOpen(results[selection].url)
    }

    private func row(for node: WorkspaceFileNode, isSelected: Bool) -> some View {
        HStack(spacing: Spacing.medium) {
            Image(systemName: "doc.text").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(node.name).lineLimit(1).truncationMode(.middle)
                Text(WorkspaceFolderTree.displayPath(for: node.url, workspaceRoot: workspaceRoot))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .padding(.vertical, Spacing.xSmall)
        .padding(.horizontal, Spacing.medium)
        .background(
            RoundedRectangle(cornerRadius: CornerRadius.control)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
        )
    }
}
