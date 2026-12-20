import UIKit

/// A folder picker for "Move to…": browse the store's folder tree and choose a
/// destination. Navigating into a folder pushes another level; "Move Here"
/// commits to the current folder. Disabled for invalid destinations — the
/// items' own shared parent (a no-op, since a batch selection is always
/// scoped to one source folder) or, for a folder among `items`, itself or
/// anything inside it (a cycle).
final class MoveDestinationPicker: UIViewController {
    private let items: [MyFilesItem]
    private let directory: URL
    private let store: MyFilesStore
    /// Called with the chosen destination folder; the host performs the
    /// move(s) so it can coordinate an open document and reload.
    private let onMove: (URL) -> Void

    private enum Section { case main }
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, MyFilesItem>!
    private var registration: UICollectionView.CellRegistration<UICollectionViewListCell, MyFilesItem>!
    private let emptyLabel = UILabel()

    init(items: [MyFilesItem], directory: URL, store: MyFilesStore, onMove: @escaping (URL) -> Void) {
        self.items = items
        self.directory = directory
        self.store = store
        self.onMove = onMove
        super.init(nibName: nil, bundle: nil)
        title = directory.standardizedFileURL == MyFilesStore.documentsRoot.standardizedFileURL
            ? NSLocalizedString("My Files", comment: "")
            : directory.lastPathComponent
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.backgroundColor = .clear
        let layout = UICollectionViewCompositionalLayout.list(using: config)
        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.delegate = self
        view.addSubview(collectionView)

        registration = UICollectionView.CellRegistration<UICollectionViewListCell, MyFilesItem> { cell, _, folder in
            var content = cell.defaultContentConfiguration()
            content.text = folder.displayName
            content.image = UIImage(systemName: "folder.fill")
            content.imageProperties.tintColor = UIColor(named: "AccentColor") ?? cell.tintColor
            cell.contentConfiguration = content
            cell.accessories = [.disclosureIndicator()]
        }
        dataSource = UICollectionViewDiffableDataSource<
            Section,
            MyFilesItem
        >(collectionView: collectionView) { [weak self] cv, indexPath, folder in
            guard let self else { return nil }
            return cv.dequeueConfiguredReusableCell(using: self.registration, for: indexPath, item: folder)
        }

        emptyLabel.text = NSLocalizedString("No folders here. Move it into this folder, or pick another.", comment: "")
        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.textColor = .tertiaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -30),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 36),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -36)
        ])

        configureNavigationItems()
        reload()
    }

    private func configureNavigationItems() {
        // Cancel only on the root picker; pushed levels get a Back button.
        if navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                systemItem: .cancel,
                primaryAction: UIAction { [weak self] _ in
                    self?.dismiss(animated: true)
                }
            )
        }
        let moveHere = UIBarButtonItem(
            title: NSLocalizedString("Move Here", comment: ""),
            primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                let onMove = self.onMove
                let destination = self.directory
                self.dismiss(animated: true) { onMove(destination) }
            }
        )
        moveHere.style = .done
        moveHere.isEnabled = isValidDestination
        navigationItem.rightBarButtonItem = moveHere
    }

    /// Folders the picker shows: subfolders of the current directory, minus any
    /// folder being moved (you can't move it into itself).
    private func reload() {
        let excluded = Set(items.map { $0.url.standardizedFileURL })
        let folders = store.items(in: directory, sort: .name, ascending: true)
            .filter { $0.isDirectory && !excluded.contains($0.url.standardizedFileURL) }
        var snapshot = NSDiffableDataSourceSnapshot<Section, MyFilesItem>()
        snapshot.appendSections([.main])
        snapshot.appendItems(folders, toSection: .main)
        dataSource.apply(snapshot, animatingDifferences: false)
        emptyLabel.isHidden = !folders.isEmpty
    }

    /// The current folder is a valid destination unless it is the moved items'
    /// existing shared parent (a no-op — a batch selection is always scoped to
    /// one source folder, so any single item's parent represents them all), or,
    /// for a folder among `items`, that folder itself or a descendant of it.
    private var isValidDestination: Bool {
        let dest = directory.standardizedFileURL
        if let first = items.first, dest == first.url.deletingLastPathComponent().standardizedFileURL {
            return false
        }
        for item in items where item.isDirectory {
            let itemPath = item.url.standardizedFileURL.path
            if dest.path == itemPath || dest.path.hasPrefix(itemPath + "/") { return false }
        }
        return true
    }
}

extension MoveDestinationPicker: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let folder = dataSource.itemIdentifier(for: indexPath) else { return }
        let child = MoveDestinationPicker(items: items, directory: folder.url, store: store, onMove: onMove)
        navigationController?.pushViewController(child, animated: true)
    }
}
