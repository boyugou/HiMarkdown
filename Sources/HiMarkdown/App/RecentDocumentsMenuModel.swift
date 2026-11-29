import Combine
import Foundation

@MainActor
final class RecentDocumentsMenuModel: ObservableObject {
    static let emptyStateTitle = "No Recent Documents"
    static let emptyStateHelpText = "There are no recent Markdown documents to open."
    static let clearTitle = "Clear Menu"
    static let clearHelpText = "Clear the recent document history."

    @Published private(set) var urls: [URL]
    @Published private(set) var canClear: Bool
    var items: [RecentDocumentsMenuItem] {
        RecentDocumentsMenuItem.makeItems(for: urls)
    }
    var isEmpty: Bool {
        urls.isEmpty
    }

    private var cancellable: AnyCancellable?

    init(store: RecentDocumentsStore = .shared) {
        self.urls = store.urls
        self.canClear = store.hasStoredEntries
        cancellable = NotificationCenter.default
            .publisher(for: RecentDocumentsStore.didChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.urls = store.urls
                self?.canClear = store.hasStoredEntries
            }
    }
}
