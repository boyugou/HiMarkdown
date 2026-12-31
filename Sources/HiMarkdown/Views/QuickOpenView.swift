import PlatformKit
import SwiftUI

/// The Quick Open palette (⌘⇧P): a search field over the workspace folder's
/// files, ranked by `WorkspaceQuickOpen`. ↑/↓ move the selection, Return opens
/// the selected result, clicking a row opens that file, and Escape dismisses.
struct QuickOpenView: View {
    let files: [WorkspaceFileNode]
    let workspaceRoot: URL?
    let recentPaths: [String]
    let onOpen: (URL) -> Void
    let onCancel: () -> Void

    @State private var query = ""
    @State private var selection = WorkspaceQuickOpen.Selection()
    @State private var index: WorkspaceQuickOpen.Index?
    @FocusState private var fieldFocused: Bool

    private var request: WorkspaceQuickOpen.Request {
        .init(folder: .init(files: files, recentPaths: recentPaths, root: workspaceRoot), query: query)
    }

    var body: some View {
        let input = request
        let indexed = index?.folder == input.folder ? input : nil
        let ready = selection.isShowing(input)
        let selected = ready ? selection.selectedURL : nil
        VStack(spacing: 0) {
            TextField(L("Open Quickly"), text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .padding(.horizontal, Spacing.xLarge)
                .padding(.vertical, Spacing.large)
                .focused($fieldFocused)
                .onSubmit {
                    if let url = selection.submit(request) { onOpen(url) }
                }

            Divider()

            if selection.sections.isEmpty {
                ZStack {
                    if ready {
                        Text(query.isEmpty ? L("No files in this folder.") : L("No matches."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(selection.sections) { section in
                            Section {
                                ForEach(section.files) { node in
                                    Button {
                                        guard selection.isShowing(request) else { return }
                                        onOpen(node.url)
                                    } label: {
                                        row(for: node, isSelected: node.url == selected)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(node.url == selected ? .isSelected : [])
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
                    .allowsHitTesting(ready)
                    .accessibilityHidden(!ready)
                    .onChange(of: selected, initial: true) { _, url in
                        if let url { proxy.scrollTo(url) }
                    }
                }
            }
        }
        .frame(width: 540, height: 420)
        .onAppear { fieldFocused = true }
        .task(id: input.folder) { await prepareIndex(for: input.folder) }
        .task(id: indexed) {
            if let indexed, let index { await update(indexed, using: index) }
        }
        .onKeyPress(.downArrow) { selection.move(1, for: request); return .handled }
        .onKeyPress(.upArrow) { selection.move(-1, for: request); return .handled }
        .onExitCommand {
            selection.cancel()
            onCancel()
        }
    }

    /// A burst of typing must not restart the folder's file-system work.
    private func prepareIndex(for folder: WorkspaceQuickOpen.Folder) async {
        let worker = Task.detached(priority: .userInitiated) { WorkspaceQuickOpen.Index(folder) }
        let prepared = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        if !Task.isCancelled { index = prepared }
    }

    private func update(_ input: WorkspaceQuickOpen.Request, using index: WorkspaceQuickOpen.Index) async {
        guard !Task.isCancelled else { return }
        selection.begin(input)
        let worker = Task.detached(priority: .userInitiated) { index.sections(query: input.query) }
        let sections = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, request == input else { return }
        if let url = selection.show(sections, for: input) { onOpen(url) }
    }

    private func row(for node: WorkspaceFileNode, isSelected: Bool) -> some View {
        let path = WorkspaceFolderTree.displayPath(for: node.url, workspaceRoot: workspaceRoot)
        return HStack(spacing: Spacing.medium) {
            Image(systemName: "doc.text").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(node.name).lineLimit(1).truncationMode(.middle)
                if let slash = path.lastIndex(of: "/") {
                    Text(String(path[..<slash]))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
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
