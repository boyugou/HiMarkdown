import EditorKit
import MarkdownCore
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

/// Headings from one parse, ordered by their UTF-16 offsets.
final class DocumentOutline {
    let entries: [OutlineEntry]

    init(_ parsed: MarkdownParseState, projection: MarkdownClipboardProjection) {
        entries = parsed.sourceOrderedBlocks.compactMap { block in
            guard case .heading(let level) = block.kind else { return nil }
            let title = projection.text(in: block.contentRange).trimmingCharacters(in: .whitespacesAndNewlines)
            return OutlineEntry(location: block.sourceRange.location, level: level, title: title)
        }
    }

    func entry(atOrBefore location: Int) -> OutlineEntry? {
        var low = 0
        var high = entries.count
        while low < high {
            let mid = low + (high - low) / 2
            if entries[mid].location <= location { low = mid + 1 } else { high = mid }
        }
        return low > 0 ? entries[low - 1] : nil
    }
}

private final class OutlineCell: UICollectionViewListCell {
    var entry: OutlineEntry? {
        didSet { setNeedsUpdateConfiguration() }
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        guard let entry else { return }
        let level = entry.level
        let title = entry.title.isEmpty
            ? String.localizedStringWithFormat(NSLocalizedString("Heading %d", comment: ""), level)
            : entry.title
        var content = defaultContentConfiguration().updated(for: state)
        content.text = title
        content.textProperties.numberOfLines = 0
        let traits = traitCollection
        let step: CGFloat = traits.preferredContentSizeCategory.isAccessibilityCategory ? 4 : 12
        content.directionalLayoutMargins.leading = 8 + CGFloat(level - 1) * step
        let weight: UIFont.Weight = level == 1 ? .semibold : (level == 2 ? .medium : .regular)
        let size: CGFloat = level == 1 ? 16 : (level == 2 ? 15 : 14)
        content.textProperties.font = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .systemFont(ofSize: size, weight: weight), compatibleWith: traits)
        // Indentation and size show the depth. A paler color would look disabled.
        content.textProperties.color = .label
        contentConfiguration = content

        isAccessibilityElement = true
        accessibilityAttributedLabel = NSAttributedString(
            string: title,
            attributes: [.accessibilityTextHeadingLevel: level]
        )
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get {
            var traits = super.accessibilityTraits.union([.header, .button])
            if isSelected { traits.insert(.selected) } else { traits.remove(.selected) }
            return traits
        }
        set { super.accessibilityTraits = newValue }
    }
}

/// The document outline panel — a heading navigator shown beside the editor (the
/// trailing companion to the My Files sidebar). Each row is a heading, indented
/// by level. The selected row follows the section the user is reading or editing.
/// The host handles navigation through `onSelect`.
final class DocumentOutlineViewController: UIViewController {
    /// Scrolls the editor to the chosen heading's source location.
    var onSelect: ((Int) -> Void)?

    private enum Section { case main }
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, OutlineEntry>!
    private var registration: UICollectionView.CellRegistration<OutlineCell, OutlineEntry>!
    private let emptyLabel = UILabel()
    private var outline: DocumentOutline?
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
        collectionView.accessibilityIdentifier = "document.outline"
        collectionView.delegate = self
        view.addSubview(collectionView)

        registration = UICollectionView.CellRegistration<OutlineCell, OutlineEntry> { cell, _, entry in
            cell.entry = entry
        }
    }

    private func configureDataSource() {
        dataSource = UICollectionViewDiffableDataSource<
            Section,
            OutlineEntry
        >(collectionView: collectionView) { [weak self] collectionView, indexPath, entry in
            guard let self else { return nil }
            return collectionView.dequeueConfiguredReusableCell(using: self.registration, for: indexPath, item: entry)
        }
    }

    private func configureEmptyState() {
        emptyLabel.text = NSLocalizedString("No headings yet", comment: "")
        emptyLabel.font = .preferredFont(forTextStyle: .subheadline)
        emptyLabel.adjustsFontForContentSizeCategory = true
        emptyLabel.textColor = .secondaryLabel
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

    func update(outline: DocumentOutline, activeLocation: Int?) {
        self.activeLocation = activeLocation
        let previous = self.outline
        self.outline = outline
        if previous === outline || previous?.entries == outline.entries {
            highlightActiveEntry()
            return
        }
        var snapshot = NSDiffableDataSourceSnapshot<Section, OutlineEntry>()
        snapshot.appendSections([.main])
        snapshot.appendItems(outline.entries, toSection: .main)
        dataSource.apply(snapshot, animatingDifferences: false) { [weak self] in
            self?.highlightActiveEntry()
        }
        emptyLabel.isHidden = !outline.entries.isEmpty
        collectionView.isHidden = outline.entries.isEmpty
    }

    private func highlightActiveEntry() {
        let selected = collectionView.indexPathsForSelectedItems?.first
        let entry = activeLocation.flatMap { outline?.entry(atOrBefore: $0) }
        let target = entry.flatMap { dataSource.indexPath(for: $0) }
        guard selected != target else { return }
        if let selected { collectionView.deselectItem(at: selected, animated: false) }
        if let target {
            let visible = collectionView.indexPathsForVisibleItems.contains(target)
            collectionView.selectItem(at: target, animated: false, scrollPosition: visible ? [] : .centeredVertically)
        }
    }
}

extension DocumentOutlineViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let entry = dataSource.itemIdentifier(for: indexPath) else { return }
        onSelect?(entry.location)
    }
}
