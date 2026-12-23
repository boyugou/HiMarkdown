import SwiftUI

extension View {
    /// Keeps `folders` equal to the pinned and recent folders that still exist.
    func loadingRecentFolders(into folders: Binding<[RecentFolderMenuEntry]>) -> some View {
        modifier(RecentFoldersLoader(folders: folders))
    }
}

private struct RecentFoldersLoader: ViewModifier {
    @Binding var folders: [RecentFolderMenuEntry]
    @State private var revision = 0

    func body(content: Content) -> some View {
        content
            .task(id: revision) {
                // Looks up every folder on disk, which can be on a slow volume.
                let entries = await Task.detached(priority: .utility) { RecentFoldersStore.shared.menuEntries() }.value
                if !Task.isCancelled { folders = entries }
            }
            .onReceive(NotificationCenter.default.publisher(for: RecentFoldersStore.didChangeNotification)) { _ in
                revision &+= 1
            }
    }
}
