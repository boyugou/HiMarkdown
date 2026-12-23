import UIKit
import UniformTypeIdentifiers

/// iPad drag-and-drop for My Files: drag a document out to another app (it
/// receives the `.md` file), drop external `.md`/text files or selected text in
/// (they import into the current folder), and drag a document onto a folder row
/// to move it in. Folders aren't draggable, and drags don't start from a search
/// result (its URL may sit outside the current folder).
extension MyFilesViewController: UICollectionViewDragDelegate {
    func collectionView(
        _ collectionView: UICollectionView,
        itemsForBeginning session: UIDragSession,
        at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard !isSearching, let item = item(at: indexPath), !item.isDirectory, item.outside == nil else { return [] }
        let provider = NSItemProvider(contentsOf: item.url) ?? NSItemProvider()
        provider.suggestedName = item.displayName
        // Dropped at the edge of the screen, it opens in a window of its own.
        if let activity = SceneDelegate.activity(for: item.url, in: locations) {
            provider.registerObject(activity, visibility: .all)
        }
        let drag = UIDragItem(itemProvider: provider)
        drag.localObject = item.url
        return [drag]
    }
}

extension MyFilesViewController: UICollectionViewDropDelegate {
    private static let acceptedDropTypes = [
        "net.daringfireball.markdown",
        UTType.plainText.identifier,
        UTType.text.identifier,
        UTType.fileURL.identifier
    ]

    func collectionView(_ collectionView: UICollectionView, canHandle session: UIDropSession) -> Bool {
        !isSearching && session.hasItemsConforming(toTypeIdentifiers: Self.acceptedDropTypes)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        dropSessionDidUpdate session: UIDropSession,
        withDestinationIndexPath destinationIndexPath: IndexPath?
    ) -> UICollectionViewDropProposal {
        if isSearching { return UICollectionViewDropProposal(operation: .cancel) }
        let isLocal = session.localDragSession != nil
        // A local document dropped onto a folder row moves into it.
        if isLocal, let dest = destinationIndexPath, let target = item(at: dest), target.isDirectory,
           target.outside == nil {
            return UICollectionViewDropProposal(operation: .move, intent: .insertIntoDestinationIndexPath)
        }
        // A local document dropped anywhere else has no meaning (order is by the
        // sort, not manual) — don't offer an insertion affordance.
        if isLocal { return UICollectionViewDropProposal(operation: .cancel) }
        // External content imports into the current folder.
        return UICollectionViewDropProposal(operation: .copy, intent: .insertAtDestinationIndexPath)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        performDropWith coordinator: UICollectionViewDropCoordinator
    ) {
        let dragItems = coordinator.items.map(\.dragItem)
        // Move local documents into a folder row.
        if coordinator.session.localDragSession != nil,
           let dest = coordinator.destinationIndexPath, let folder = item(at: dest), folder.isDirectory,
           folder.outside == nil {
            let documents = dragItems.compactMap { dragItem -> MyFilesItem? in
                guard let source = dragItem.localObject as? URL else { return nil }
                return MyFilesItem(url: source, isDirectory: false, modifiedDate: .distantPast, size: 0)
            }
            moveItems(documents, into: folder.url)
            return
        }
        // Import external files / text into the current folder.
        for dragItem in dragItems where !(dragItem.localObject is URL) {
            let provider = dragItem.itemProvider
            let suggested = provider.suggestedName
            Task { [weak self] in
                if let file = try? await Self.loadDroppedFile(from: provider) {
                    self?.finishDropImport { try $0.importFile(at: file, into: $1, move: true) }
                } else if let text = try? await Self.loadDroppedText(from: provider) {
                    self?.finishDropImport { try $0.importText(text, suggestedName: suggested, into: $1) }
                }
            }
        }
    }

    private func finishDropImport(_ work: (MyFilesStore, URL) throws -> URL) {
        do {
            _ = try work(store, directory)
            reload(animated: true)
            Haptics.success()
        } catch {
            presentError(error)
        }
    }

    // Continuation wrappers run the provider's off-main completion without
    // capturing any main-actor state (the file copy happens inside the closure
    // because the provided URL is valid only there); see the search path's note
    // on the Swift 6 main-actor/background-queue trap.
    private static func loadDroppedFile(from provider: NSItemProvider) async throws -> URL? {
        let textTypes = ["net.daringfireball.markdown", UTType.plainText.identifier, UTType.text.identifier]
        guard let type = textTypes.first(where: provider.hasItemConformingToTypeIdentifier) else { return nil }
        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown)); return
                }
                let temp = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(url.pathExtension.isEmpty ? "md" : url.pathExtension)
                do {
                    try FileManager.default.copyItem(at: url, to: temp)
                    continuation.resume(returning: temp)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func loadDroppedText(from provider: NSItemProvider) async throws -> String? {
        guard provider.canLoadObject(ofClass: NSString.self) else { return nil }
        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: NSString.self) { object, error in
                if let string = object as? NSString {
                    continuation.resume(returning: string as String)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }
}
