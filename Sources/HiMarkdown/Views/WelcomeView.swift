import AppKit
import Combine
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

/// Quiet empty-state screen shown when no document has been loaded or created
/// yet. Offers New / Open buttons, a short Recent list, and a keyboard tip
/// footer. Selecting a Recent row posts ``Notification/openHiMarkdownFileURL``
/// so ``ContentView`` performs the actual document swap through its existing
/// unsaved-changes plumbing.
struct WelcomeView: View {
    @StateObject private var recents = RecentRowsModel()

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            VStack {
                Spacer()

                VStack(spacing: 24) {
                    appIcon

                    VStack(spacing: 6) {
                        Text(L("Hi Markdown"))
                            .font(.title)
                            .fontWeight(.semibold)
                        Text(L("Native macOS Markdown writing"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 10) {
                        Button {
                            NotificationCenter.default.post(name: .newHiMarkdownDocument, object: nil)
                        } label: {
                            Label(L("New Document"), systemImage: "doc.badge.plus")
                                .frame(minWidth: 130)
                        }
                        .controlSize(.large)

                        Button {
                            NotificationCenter.default.post(name: .openHiMarkdownDocument, object: nil)
                        } label: {
                            Label(L("Open File\u{2026}"), systemImage: "doc")
                                .frame(minWidth: 130)
                        }
                        .controlSize(.large)

                        Button {
                            NotificationCenter.default.post(name: .openHiMarkdownFolder, object: nil)
                        } label: {
                            Label(L("Open Folder\u{2026}"), systemImage: "folder")
                                .frame(minWidth: 130)
                        }
                        .controlSize(.large)
                    }
                    .buttonStyle(.borderedProminent)

                    if !recents.urls.isEmpty {
                        recentList
                    }
                }
                .frame(maxWidth: 480)
                .padding(.horizontal, 32)

                Spacer()

                Text(L("\u{2318}N new \u{00B7} \u{2318}O open file \u{00B7} \u{2318}\u{21E7}O open folder \u{00B7} \u{2318}\u{21E7}P quick open"))
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 16)
            }
        }
    }

    private var appIcon: some View {
        Group {
            if let icon = NSApp?.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "doc.text")
                    .resizable()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 96, height: 96)
    }

    private var recentList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Recent"))
                .font(.headline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)

            VStack(spacing: 0) {
                ForEach(Array(recents.urls.prefix(5)), id: \.self) { url in
                    RecentRow(url: url) {
                        NotificationCenter.default.post(name: .openHiMarkdownFileURL, object: url)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
        }
        .padding(.top, 8)
    }
}

private struct RecentRow: View {
    let url: URL
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        let presentation = RecentDocumentRowPresentation(url: url)

        Button(action: action) {
            HStack {
                Text(presentation.fileName)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 16)
                Text(presentation.parentFolderName)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.12) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(presentation.accessibilityLabel)
        .help(presentation.helpText)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// Observable wrapper around ``RecentDocumentsStore/shared`` that republishes
/// the current ``urls`` whenever the store posts
/// ``RecentDocumentsStore/didChangeNotification``, so SwiftUI views rebuild on
/// recent-list mutations.
private final class RecentRowsModel: ObservableObject {
    @Published var urls: [URL]
    private var cancellable: AnyCancellable?

    init() {
        self.urls = RecentDocumentsStore.shared.urls
        self.cancellable = NotificationCenter.default
            .publisher(for: RecentDocumentsStore.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.urls = RecentDocumentsStore.shared.urls
            }
    }
}

#Preview {
    WelcomeView()
        .frame(width: 720, height: 540)
}
