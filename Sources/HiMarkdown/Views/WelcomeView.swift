import AppKit
import PlatformKit
import SwiftUI

/// Pure predicate deciding whether the welcome screen should replace the editor
/// for a given document.
///
/// The welcome view is shown only when the document is the empty-document
/// sentinel: an unedited "Untitled" buffer with no file URL, no current text,
/// and no saved text. Any of: a non-nil ``MarkdownDocument/fileURL``, a
/// non-empty ``MarkdownDocument/text``, or a non-empty
/// ``MarkdownDocument/savedText`` returns the user to the editor layout.
enum WelcomeViewVisibility {
    static func shouldShowWelcome(for document: MarkdownDocument) -> Bool {
        document.fileURL == nil
            && document.text.isEmpty
            && document.savedText.isEmpty
    }
}

/// The window without a document: ways to start, and what was open lately.
struct WelcomeView: View {
    var newDocument: () -> Void = {}
    var openDocument: () -> Void = {}
    var openFolder: () -> Void = {}
    var openRecentDocument: (URL) -> Void = { _ in }
    var openRecentFolder: (URL) -> Void = { _ in }

    @ObservedObject private var recentDocuments = RecentDocumentsMenuModel.shared
    @State private var recentFolders: [RecentFolderMenuEntry] = []

    var body: some View {
        GeometryReader { window in
            ScrollView {
                VStack(spacing: Spacing.xxLarge) {
                    appIcon
                    Text(L("Hi Markdown"))
                        .font(.title)
                        .fontWeight(.semibold)
                    startButtons
                    recentItems
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, Spacing.xxxLarge)
                .padding(.vertical, Spacing.xLarge)
                .frame(maxWidth: .infinity, minHeight: window.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(nsColor: .windowBackgroundColor), ignoresSafeAreaEdges: .all)
        .onAppear { recentDocuments.refreshAvailability() }
        .loadingRecentFolders(into: $recentFolders)
    }

    @ViewBuilder
    private var appIcon: some View {
        if let icon = NSApp?.applicationIconImage {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
        }
    }

    private var startButtons: some View {
        HStack(spacing: Spacing.medium) {
            Button(L("New Document"), action: newDocument)
                .buttonStyle(.borderedProminent)
            Button(L("Open…"), action: openDocument)
            Button(L("Open Folder…"), action: openFolder)
        }
        .controlSize(.large)
    }

    private var recentItems: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            if !recentDocuments.urls.isEmpty {
                recentSection(
                    L("Recent Documents"), Array(recentDocuments.urls.prefix(5)), open: openRecentDocument
                )
            }
            if !recentFolders.isEmpty {
                recentSection(
                    L("Recent Folders"), recentFolders.prefix(3).map(\.url), isFolder: true, open: openRecentFolder
                )
            }
        }
    }

    private func recentSection(
        _ title: String, _ urls: [URL], isFolder: Bool = false, open: @escaping (URL) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, Spacing.medium)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(urls, id: \.self) { url in
                    RecentItemRow(
                        presentation: RecentItemRowPresentation(url: url, isFolder: isFolder),
                        symbol: isFolder ? "folder" : "doc.text"
                    ) { open(url) }
                }
            }
        }
    }
}

private struct RecentItemRow: View {
    let presentation: RecentItemRowPresentation
    let symbol: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.medium) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                ViewThatFits(in: .horizontal) {
                    names(folderWidth: nil)
                    names(folderWidth: 140)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.small)
            .contentShape(Rectangle())
            .background(
                isHovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                in: .rect(cornerRadius: CornerRadius.control, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(presentation.accessibilityLabel)
        .help(presentation.helpText)
        .onHover { isHovered = $0 }
    }

    private func names(folderWidth: CGFloat?) -> some View {
        HStack(spacing: Spacing.medium) {
            // The end of a name tells versions and file types apart.
            Text(presentation.fileName)
                .truncationMode(.middle)
            Spacer(minLength: Spacing.large)
            Text(presentation.parentFolderName)
                .foregroundStyle(.secondary)
                .truncationMode(.middle)
                .frame(maxWidth: folderWidth, alignment: .trailing)
                .fixedSize(horizontal: folderWidth != nil, vertical: false)
        }
    }
}

#Preview {
    WelcomeView()
        .frame(width: 720, height: 540)
}
