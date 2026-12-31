import PlatformKit
import SwiftUI

/// Keep the sheet in front of the previous selection until the chosen file is ready.
/// Escape abandons just this read, including one restarted after a folder move.
struct WorkspaceDocumentPicker: View {
    enum Mode: Identifiable {
        case quickOpen, find
        var id: Self { self }
    }

    let mode: Mode
    let folder: WorkspaceFolder?
    let initialQuery: String
    let search: (String, WorkspaceSearchOptions) async -> [WorkspaceSearchFileResult]
    let open: (URL, WorkspaceSearchMatch?, @escaping @MainActor () -> Void) -> DocumentOpenRequests.Cancel?

    @Environment(\.dismiss) private var dismiss
    @State private var dismissed = false
    @State private var showsProgress = false
    @State private var opening: (url: URL, cancel: DocumentOpenRequests.Cancel)?

    var body: some View {
        results
            .disabled(opening != nil)
            .overlay(alignment: .bottom) {
                if let opening, showsProgress { progress(for: opening.url) }
            }
            .task(id: opening?.url) {
                guard opening != nil else { return }
                // The sheet protects typing immediately. Leave quick local opens
                // free of a progress bar that would flash during dismissal.
                try? await Task.sleep(for: .milliseconds(200))
                if !Task.isCancelled, !dismissed { showsProgress = true }
            }
            .onExitCommand(perform: cancel)
            .onDisappear { opening?.cancel() }
    }

    @ViewBuilder
    private var results: some View {
        switch mode {
        case .quickOpen:
            QuickOpenView(
                files: WorkspaceQuickOpen.flattenFiles(folder?.nodes ?? []),
                workspaceRoot: folder?.url,
                recentPaths: RecentDocumentsStore.shared.pathsForRanking,
                onOpen: { select($0, match: nil) },
                onCancel: cancel
            )
        case .find:
            FindInFolderView(
                search: search,
                workspaceRoot: folder?.url,
                onOpenMatch: { select($0.fileURL, match: $0) },
                onCancel: cancel,
                initialQuery: initialQuery
            )
        }
    }

    private func select(_ url: URL, match: WorkspaceSearchMatch?) {
        guard opening == nil, !dismissed else { return }
        guard let cancel = open(url, match, finish) else {
            // Already open, possibly in another window.
            finish()
            return
        }
        opening = (url, cancel)
    }

    private func cancel() {
        opening?.cancel()
        finish()
    }

    private func finish() {
        guard !dismissed else { return }
        dismissed = true
        dismiss()
    }

    private func progress(for url: URL) -> some View {
        HStack(spacing: Spacing.medium) {
            ProgressView().controlSize(.small)
            Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(L("Cancel"), action: cancel).keyboardShortcut(.cancelAction)
        }
        .padding(Spacing.large)
        .background(.regularMaterial)
    }
}
