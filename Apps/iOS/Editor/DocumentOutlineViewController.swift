import UIKit

/// One heading in the document outline: its nesting level, display title, and the
/// source character offset to scroll to. `id` is the source location, stable
/// enough across a render to keep the diffable list from rebuilding every row.
struct OutlineEntry: Hashable {
    let location: Int
    let level: Int
    let title: String

    var id: Int { location }
}

/// The document outline panel — a heading navigator shown beside the editor (the
/// trailing companion to the My Files sidebar). Each row is a heading, indented
/// by level, that scrolls the editor to it; the heading the caret currently sits
/// in is highlighted so the reader keeps their place. Purely presentational: it
/// holds no editor state and talks back through `onSelect`.
final class DocumentOutlineViewController: UIViewController {
    /// Scrolls the editor to the chosen heading's source location.
    var onSelect: ((Int) -> Void)?

    private enum Section { case main }
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, OutlineEntry>!
    private var registration: UICollectionView.CellRegistration<UICollectionViewListCell, OutlineEntry>!
    private let emptyLabel = UILabel()
    private var activeLocation: Int?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = NSLocalizedString("Outline", comment: "")
        navigationItem.largeTitleDisplayMode = .never
        configureCollectionView()
        configureDataSource()
        configureEmptyState()
    }

    private func configureCollectionView() {
        var config = UICollectionLayoutListConfiguration(appearance: .sidebar)
        config.headerMode = .none
        config.backgroundColor = .clear
        config.showsSeparators = false
        let layout = UICollectionViewCompositionalLayout.list(using: config)

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        view.addSubview(collectionView)

        registration = UICollectionView.CellRegistration<UICollectionViewListCell, OutlineEntry> { cell, _, entry in
            var content = cell.defaultContentConfiguration()
            content.text = entry.title
            content.textProperties.numberOfLines = 2
            // Depth reads as indentation plus a quieter, lighter style: a level-1
            // heading is prominent; deeper headings recede.
            content.directionalLayoutMargins.leading = 8 + CGFloat(max(0, entry.level - 1)) * 16
            let weight: UIFont.Weight = entry.level <= 1 ? .semibold : (entry.level == 2 ? .medium : .regular)
            let size: CGFloat = entry.level <= 1 ? 16 : (entry.level == 2 ? 15 : 14)
            content.textProperties.font = .systemFont(ofSize: size, weight: weight)
            content.textProperties.color = entry.level <= 2 ? .label : .secondaryLabel
            cell.contentConfiguration = content
        }
    }

    private func configureDataSource() {
        dataSource = UICollectionViewDiffableDataSource<Section, OutlineEntry>(collectionView: collectionView) { [weak self] collectionView, indexPath, entry in
            guard let self else { return nil }
            return collectionView.dequeueConfiguredReusableCell(using: self.registration, for: indexPath, item: entry)
        }
    }

    private func configureEmptyState() {
        emptyLabel.text = NSLocalizedString("No headings yet", comment: "")
        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.textColor = .tertiaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.isHidden = true
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -20),
            emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)
        ])
    }

    /// Replaces the outline with the document's headings and highlights the one
    /// containing `activeLocation` (the caret's heading). Cheap to call on every
    /// render — the diff keeps unchanged rows in place.
    func update(entries: [OutlineEntry], activeLocation: Int?) {
        self.activeLocation = activeLocation
        var snapshot = NSDiffableDataSourceSnapshot<Section, OutlineEntry>()
        snapshot.appendSections([.main])
        snapshot.appendItems(entries, toSection: .main)
        dataSource.apply(snapshot, animatingDifferences: false) { [weak self] in
            self?.highlightActiveEntry(entries)
        }
        emptyLabel.isHidden = !entries.isEmpty
        collectionView.isHidden = entries.isEmpty
    }

    /// Selects the last heading at or before the caret — the section the reader is
    /// currently in — so the outline tracks the editor.
    private func highlightActiveEntry(_ entries: [OutlineEntry]) {
        collectionView.indexPathsForSelectedItems?.forEach { collectionView.deselectItem(at: $0, animated: false) }
        guard let activeLocation,
              let current = entries.last(where: { $0.location <= activeLocation }),
              let indexPath = dataSource.indexPath(for: current) else { return }
        collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
    }
}

extension DocumentOutlineViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let entry = dataSource.itemIdentifier(for: indexPath) else { return }
        onSelect?(entry.location)
    }
}
