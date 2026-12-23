import PlatformKit
import SwiftUI

/// Lists every Markdown document open in the window so the user can switch
/// between them. The sidebar is the workspace surface: a row per open file,
/// with the active tab highlighted, a small dirty dot when the document has
/// unsaved changes, and a hover-revealed close button. The "+" affordance at
/// the top opens a new untitled tab.
struct SidebarView: View {
    let workspace: MarkdownDocumentWorkspace
    let onSelectDocument: (UUID) -> Void
    let onAddDocument: () -> Void
    let onCloseDocument: (Int) -> Void
    var onOpenDocumentInNewWindow: (UUID) -> Void = { _ in }
    var workspaceFolder: WorkspaceFolder?
    var onOpenFolder: () -> Void = {}
    var onCloseFolder: () -> Void = {}
    var onOpenFile: (URL) -> Void = { _ in }
    var onOpenFileInNewWindow: (URL) -> Void = { _ in }
    var onNewFile: (URL) -> Void = { _ in }
    var onNewFolder: (URL) -> Void = { _ in }
    var onRevealInFinder: (URL) -> Void = { _ in }
    var onCopyPath: (URL) -> Void = { _ in }
    var onRename: (URL) -> Void = { _ in }
    var onDuplicate: (URL) -> Void = { _ in }
    var onMoveToTrash: (URL) -> Void = { _ in }
    var onSortChanged: () -> Void = {}
    var onOpenFolderURL: (URL) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WorkspaceFolderView(
                folder: workspaceFolder,
                activeFileURL: workspace.documents.indices.contains(workspace.activeIndex)
                    ? workspace.documents[workspace.activeIndex].fileURL
                    : nil,
                onOpenFolder: onOpenFolder,
                onCloseFolder: onCloseFolder,
                onOpenFile: onOpenFile,
                onOpenFileInNewWindow: onOpenFileInNewWindow,
                onNewFile: onNewFile,
                onNewFolder: onNewFolder,
                onRevealInFinder: onRevealInFinder,
                onCopyPath: onCopyPath,
                onRename: onRename,
                onDuplicate: onDuplicate,
                onMoveToTrash: onMoveToTrash,
                onSortChanged: onSortChanged,
                onOpenFolderURL: onOpenFolderURL
            )

            Divider()

            header

            Divider()

            List(selection: selectionBinding) {
                ForEach(Array(workspace.documents.enumerated()), id: \.element.sessionID) { index, document in
                    DocumentRowView(
                        document: document,
                        isActive: index == workspace.activeIndex,
                        onClose: { onCloseDocument(index) },
                        // The only tab of a window already has a window of its own.
                        onOpenInNewWindow: workspace.documents.count > 1
                            ? { onOpenDocumentInNewWindow(document.sessionID) }
                            : nil
                    )
                    .tag(document.sessionID)
                }
            }
            .listStyle(.sidebar)
        }
        .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
    }

    private var header: some View {
        HStack {
            Text(L("Open Files"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            Spacer()

            Button(action: onAddDocument) {
                Image(systemName: "plus")
                    .imageScale(.small)
            }
            .buttonStyle(.borderless)
            .help(L("New Markdown Document"))
            .accessibilityLabel(L("New document"))
        }
        .padding(.horizontal, Spacing.xLarge)
        .padding(.vertical, Spacing.medium)
    }

    private var selectionBinding: Binding<UUID?> {
        Binding(
            get: { workspace.activeDocumentID },
            set: { newValue in
                if let id = newValue {
                    onSelectDocument(id)
                }
            }
        )
    }
}

private struct DocumentRowView: View {
    let document: MarkdownDocument
    let isActive: Bool
    let onClose: () -> Void
    let onOpenInNewWindow: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Image(systemName: "doc.text")
                .foregroundStyle(.secondary)
                .frame(width: 14)

            VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                Text(document.displayedTitle)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 4)

            Circle()
                .fill(.secondary)
                .frame(width: 6, height: 6)
                .opacity(SidebarDocumentRowLayout.dirtyIndicatorOpacity(isDirty: document.isDirty))
                .frame(width: SidebarDocumentRowLayout.dirtyIndicatorSlotWidth)
                .accessibilityHidden(!document.isDirty)
                .accessibilityLabel(L("Unsaved changes"))

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .opacity(SidebarDocumentRowLayout.closeButtonOpacity(isHovering: hovering))
            .frame(width: SidebarDocumentRowLayout.closeButtonSlotWidth)
            .allowsHitTesting(hovering)
            .accessibilityHidden(!hovering)
            .help(L("Close tab"))
            .accessibilityLabel(String(format: L("Close %@"), document.displayedTitle))
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        // The visual close button is revealed on hover (opacity 0 otherwise),
        // so it is unreachable by keyboard/VoiceOver. Expose the close action on
        // the row itself so assistive tech always has a discoverable path,
        // independent of pointer hover.
        .accessibilityAction(named: Text(L("Close tab"))) { onClose() }
        .contextMenu {
            Button(L("Open in New Window")) { onOpenInNewWindow?() }
                .disabled(onOpenInNewWindow == nil)
            Divider()
            Button(L("Close Tab"), action: onClose)
        }
    }

    private var subtitle: String? {
        if let parent = document.fileURL?.deletingLastPathComponent().lastPathComponent {
            return parent
        }
        return document.isAutosavedUntitled ? L("Draft") : nil
    }
}

struct SidebarDocumentRowLayout {
    static let dirtyIndicatorSlotWidth: CGFloat = 10
    static let closeButtonSlotWidth: CGFloat = 18

    static func dirtyIndicatorOpacity(isDirty: Bool) -> Double {
        isDirty ? 1 : 0
    }

    static func closeButtonOpacity(isHovering: Bool) -> Double {
        isHovering ? 1 : 0
    }
}
