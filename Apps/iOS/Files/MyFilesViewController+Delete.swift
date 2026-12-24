import UIKit

/// Deleting moves items to the system's trash, so it happens at once and can be undone.
/// The Files app lists them under Recently Deleted afterwards.
extension MyFilesViewController {
    func delete(_ items: [MyFilesItem]) {
        guard !items.isEmpty else { return }
        changeFiles(items, by: { try MyFilesStore().trash($0) }, destination: { _ in nil }) { [weak self] results in
            guard let self else { return }
            endSelecting()
            let trashed = results.compactMap { item, result in (try? result.get()).map { (item: item, place: $0) } }
            let failures = results.compactMap { item, result -> (item: MyFilesItem, error: Error)? in
                if case .failure(let error) = result { (item, error) } else { nil }
            }
            // Only a place without a trash justifies deleting for good. The system gives the
            // same error for a file that is not there any more; that one needs nothing.
            let withoutTrash = failures.filter {
                ($0.error as? CocoaError)?.code == .featureUnsupported
                    && FileManager.default.fileExists(atPath: $0.item.url.path)
            }.map(\.item)
            if !trashed.isEmpty { offerUndo(for: trashed) }
            if !withoutTrash.isEmpty {
                confirmPermanentDeletion(of: withoutTrash)
            } else if let failure = failures.first(where: { ($0.error as? CocoaError)?.code != .featureUnsupported }) {
                presentError(failure.error)
            }
        }
    }

    private func offerUndo(for trashed: [(item: MyFilesItem, place: URL)]) {
        Haptics.warning()
        let message = trashed.count == 1
            ? String(
                format: NSLocalizedString("Deleted \u{201C}%@\u{201D}", comment: ""), trashed[0].item.displayName
            )
            : String(format: NSLocalizedString("Deleted %d items", comment: ""), trashed.count)
        ActionToast.present(
            in: view, message: message, actionTitle: NSLocalizedString("Undo", comment: ""),
            accent: MarkdownAccent.currentColor
        ) { [weak self] in
            guard let self else { return }
            Task {
                let error = await FileMoves.shared.inTurn {
                    await Task.detached(priority: .userInitiated) { () -> Error? in
                        var failure: Error?
                        for (item, place) in trashed {
                            do { try MyFilesStore().relocate(place, to: item.url) } catch { failure = error }
                        }
                        return failure
                    }.value
                }
                self.reload(animated: true)
                if let error { self.presentError(error) }
            }
        }
    }

    /// Some services have no trash.
    private func confirmPermanentDeletion(of items: [MyFilesItem]) {
        let title = items.count == 1
            ? String(
                format: NSLocalizedString("Delete \u{201C}%@\u{201D} permanently?", comment: ""), items[0].displayName
            )
            : String(format: NSLocalizedString("Delete %d items permanently?", comment: ""), items.count)
        let alert = UIAlertController(
            title: title,
            message: NSLocalizedString("There is no trash in this place, so this can't be undone.", comment: ""),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert
            .addAction(
                UIAlertAction(
                    title: NSLocalizedString("Delete", comment: ""),
                    style: .destructive
                ) { [weak self] _ in
                    self?.changeFiles(
                        items, by: { try MyFilesStore().deletePermanently($0) }, destination: { _ in nil }
                    ) { results in
                        let errors = results.compactMap { _, result -> Error? in
                            if case .failure(let error) = result { error } else { nil }
                        }
                        if let error = errors.first { self?.presentError(error) }
                    }
                }
            )
        present(alert, animated: true)
    }
}
