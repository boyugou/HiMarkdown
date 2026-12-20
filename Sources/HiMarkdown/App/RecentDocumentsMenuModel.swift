import Combine
import Foundation

@MainActor
final class RecentDocumentsMenuModel: ObservableObject {
    static let shared = RecentDocumentsMenuModel()
    static let emptyStateTitle = "No Recent Documents"
    static let emptyStateHelpText = "There are no recent Markdown documents to open."
    static let clearTitle = "Clear Menu"
    static let clearHelpText = "Clear the recent document history."

    @Published private(set) var urls: [URL] = []
    @Published private(set) var canClear = false
    var items: [RecentDocumentsMenuItem] {
        RecentDocumentsMenuItem.makeItems(for: urls)
    }

    var isEmpty: Bool {
        urls.isEmpty
    }

    private var cancellable: AnyCancellable?
    private var refreshTask: Task<Void, Never>?
    private var revision = 0
    private let store: RecentDocumentsStore

    init(store: RecentDocumentsStore = .shared) {
        self.store = store
        cancellable = NotificationCenter.default
            .publisher(for: RecentDocumentsStore.didChangeNotification, object: store)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refresh()
            }
        refresh()
    }

    func refreshAvailability() {
        if refreshTask == nil { refresh() }
    }

    private func refresh() {
        revision &+= 1
        canClear = store.hasStoredEntries
        guard canClear else {
            urls = []
            return
        }
        // A volume probe can be slow. Coalesce changes into one pending
        // refresh so several menu updates never start parallel disk probes.
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self, store] in
            while let revision = self?.revision {
                let available = await Task.detached(priority: .utility) { store.urls }.value
                guard let self else { return }
                if revision != self.revision, self.canClear { continue }
                if revision == self.revision { self.urls = available }
                self.refreshTask = nil
                return
            }
        }
    }
}
