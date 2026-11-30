import UIKit

/// The app's designed file browser over its own local store. Replaces the bare
/// system document browser as the landing surface: a grid of folders and
/// Markdown documents with create / sort / rename / duplicate / delete / share,
/// open-in-editor, and an Import entry that reaches iCloud Drive and the Files
/// app. One instance per directory; tapping a folder pushes another.
final class MyFilesViewController: UIViewController {
    let directory: URL
    private let isRoot: Bool
    let store = MyFilesStore()

    enum Section: Hashable { case main, emptyFolder, noResults(String) }
    // Internal (not private), so `+MultiSelect.swift` can drive the same
    // collection view and data source rather than duplicating the list.
    var collectionView: UICollectionView!
    var dataSource: UICollectionViewDiffableDataSource<Section, MyFilesItem>!
    private var listRegistration: UICollectionView.CellRegistration<UICollectionViewListCell, MyFilesItem>!
    /// The bottom batch-action bar shown only while selecting; see
    /// `MyFilesViewController+MultiSelect.swift`.
    var selectionToolbar: UIToolbar?

    /// The document currently open in the editor, highlighted in the list to mark
    /// it the way a mature document sidebar marks the open item.
    var selectedURL: URL? { didSet { applySelectionHighlight() } }

    /// Documents that just arrived via a share (drained on foreground), each
    /// marked with a quiet accent dot until the user opens it. Standardized URLs
    /// so membership matches regardless of path form.
    private var newlyArrivedURLs: Set<URL> = []

    private var sort: MyFilesSort {
        get { MyFilesSort(rawValue: UserDefaults.standard.string(forKey: "himarkdown.myfiles.sort") ?? "") ?? .name }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "himarkdown.myfiles.sort") }
    }
    private var ascending: Bool {
        get { UserDefaults.standard.object(forKey: "himarkdown.myfiles.asc") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "himarkdown.myfiles.asc") }
    }

    /// The chosen brand accent (teal by default), shared by the folder/document
    /// glyphs and the row selection.
    private var accent: UIColor { MarkdownAccent.currentColor }

    // Search over the current folder's subtree (names + document content). When
    // `searchResultMap` is non-nil the list shows results instead of the folder
    // listing; the map carries each hit's snippet/location for the secondary line.
    private var searchResultMap: [URL: MyFilesSearchResult]?
    private var searchTask: Task<Void, Never>?
    var isSearching: Bool { searchResultMap != nil }

    init(directory: URL = MyFilesStore.documentsRoot, title: String? = nil, isRoot: Bool = true) {
        self.directory = directory
        self.isRoot = isRoot
        super.init(nibName: nil, bundle: nil)
        self.title = title ?? (isRoot ? NSLocalizedString("My Files", comment: "") : directory.lastPathComponent)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.tintColor = accent

        configureCollectionView()
        configureDataSource()
        configureNavigationItems()

        // Re-tint the glyphs and selection when the user changes the accent.
        NotificationCenter.default.addObserver(
            self, selector: #selector(accentDidChange), name: .himarkdownAccentChanged, object: nil
        )
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Re-read on every appearance so edits, new docs, Inbox arrivals, and
        // child-folder changes show without a manual refresh.
        reload(animated: false)
    }

    private var didRunLaunchSeam = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard isRoot, !didRunLaunchSeam else { return }
        didRunLaunchSeam = true
        let env = ProcessInfo.processInfo.environment
        // Visual-QA seam: seed a few demo documents so a headless screenshot
        // shows a populated browser list (e.g. to judge row layout at a large
        // Dynamic Type size) without touching the user's own store.
        if env["HIMARKDOWN_SEED_DEMO"] != nil {
            for (name, body) in [
                ("Grocery List", "# Grocery List\n\n- flour\n- sugar\n- eggs\n"),
                ("Meeting Notes", "# Meeting Notes\n\nDiscuss the roadmap and a short list of next steps.\n"),
                ("Trip Plan", "# Trip Plan\n\nFlights, hotels, and a packing list.\n")
            ] {
                _ = try? store.createDocument(named: name, in: directory, contents: body)
            }
            reload(animated: false)
        }
        // Visual-QA seam: present the search with a fixed query, so a headless
        // screenshot shows the filtered list without keyboard injection.
        if let query = env["HIMARKDOWN_SEARCH_QUERY"] {
            if let search = navigationItem.searchController {
                search.isActive = true
                search.searchBar.text = query
                updateSearchResults(for: search)
            }
        }
    }

    private func configureCollectionView() {
        // A native sidebar list — the macOS-style left rail: rows of icon + name
        // + a quiet secondary line, a rounded selection highlight, and swipe
        // actions, rather than a grid of tiles (a home-screen idiom that reads
        // wrong as an editor sidebar).
        var config = UICollectionLayoutListConfiguration(appearance: .sidebar)
        config.headerMode = .none
        config.backgroundColor = .clear
        config.showsSeparators = false
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, let item = self.item(at: indexPath) else { return nil }
            let delete = UIContextualAction(style: .destructive, title: NSLocalizedString("Delete", comment: "")) { [weak self] _, _, done in
                self?.confirmDelete(item); done(true)
            }
            delete.image = UIImage(systemName: "trash")
            let rename = UIContextualAction(style: .normal, title: NSLocalizedString("Rename", comment: "")) { [weak self] _, _, done in
                self?.promptRename(item); done(true)
            }
            rename.image = UIImage(systemName: "pencil")
            rename.backgroundColor = .systemGray
            return UISwipeActionsConfiguration(actions: [delete, rename])
        }
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            var sectionConfig = config
            if let section = self?.dataSource?.sectionIdentifier(for: index), section != .main {
                sectionConfig.headerMode = .supplementary
            }
            let list = NSCollectionLayoutSection.list(using: sectionConfig, layoutEnvironment: environment)
            // A long empty-state message scrolls with its section.
            for header in list.boundarySupplementaryItems { header.pinToVisibleBounds = false }
            return list
        }

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.delegate = self
        collectionView.dragDelegate = self
        collectionView.dropDelegate = self
        collectionView.dragInteractionEnabled = true
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        ])

        listRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, MyFilesItem> { [weak self] cell, _, item in
            var content = cell.defaultContentConfiguration()
            content.text = item.displayName
            content.secondaryText = self?.searchSecondaryText(for: item) ?? item.subtitle()
            content.image = UIImage(systemName: item.isDirectory ? "folder.fill" : "doc.text")
            content.imageProperties.tintColor = self?.accent ?? .tintColor
            content.imageProperties.maximumSize = CGSize(width: 28, height: 28)
            content.imageToTextPadding = 12
            content.textProperties.font = .preferredFont(forTextStyle: .body)
            content.secondaryTextProperties.font = .preferredFont(forTextStyle: .caption1)
            content.secondaryTextProperties.color = .secondaryLabel
            content.textToSecondaryTextVerticalPadding = 2
            cell.contentConfiguration = content
            if self?.newlyArrivedURLs.contains(item.url.standardizedFileURL) == true, !item.isDirectory {
                let dot = UIImageView(image: UIImage(
                    systemName: "circle.fill",
                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 9)
                ))
                dot.tintColor = self?.accent
                cell.accessories = [.customView(configuration: .init(customView: dot, placement: .trailing(displayed: .always)))]
            } else {
                cell.accessories = item.isDirectory ? [.disclosureIndicator()] : []
            }
        }

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        collectionView.refreshControl = refresh
    }

    private func configureDataSource() {
        dataSource = UICollectionViewDiffableDataSource<Section, MyFilesItem>(collectionView: collectionView) { [weak self] collectionView, indexPath, item in
            guard let self else { return nil }
            return collectionView.dequeueConfiguredReusableCell(using: self.listRegistration, for: indexPath, item: item)
        }
        let emptyHeader = UICollectionView.SupplementaryRegistration<MyFilesEmptyView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            guard let self, let section = dataSource.sectionIdentifier(for: indexPath.section) else { return }
            switch section {
            case .noResults(let query): header.configureNoResults(query: query)
            case .emptyFolder: header.configure(isRoot: isRoot)
            case .main: break
            }
        }
        dataSource.supplementaryViewProvider = { collection, _, indexPath in
            collection.dequeueConfiguredReusableSupplementary(using: emptyHeader, for: indexPath)
        }
    }

    /// Re-applies the open-document highlight after a reload (the snapshot apply
    /// clears collection selection), or clears it when nothing is open.
    private func applySelectionHighlight() {
        guard let collectionView else { return }
        collectionView.indexPathsForSelectedItems?.forEach { collectionView.deselectItem(at: $0, animated: false) }
        guard let selectedURL,
              let item = dataSource.snapshot().itemIdentifiers.first(where: { $0.url == selectedURL }),
              let indexPath = dataSource.indexPath(for: item) else { return }
        collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
    }

    private func configureNavigationItems() {
        updateTitleDisplayMode()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (browser: MyFilesViewController, _) in
            browser.updateTitleDisplayMode()
        }

        let add = UIBarButtonItem(systemItem: .add, menu: makeAddMenu())
        let sortButton = UIBarButtonItem(image: UIImage(systemName: "arrow.up.arrow.down"), menu: makeSortMenu())
        navigationItem.rightBarButtonItems = [add, sortButton]
        navigationItem.leftBarButtonItem = makeSelectButton()

        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = NSLocalizedString("Search documents", comment: "")
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = true
        definesPresentationContext = true
    }

    private func updateTitleDisplayMode() {
        // Reserve room for the list below Search when the iPad keyboard is up.
        let compactTitle = traitCollection.userInterfaceIdiom == .pad
            && traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        navigationItem.largeTitleDisplayMode = compactTitle ? .never : .always
    }

    // MARK: - Data

    func reload(animated: Bool) {
        // While a search is active it owns the list; an appearance/refresh reload
        // must not replace the results with the folder listing.
        guard !isSearching else { return }
        let items = store.items(in: directory, sort: sort, ascending: ascending)
        applyItems(items, emptySection: .emptyFolder, animated: animated)
        navigationItem.rightBarButtonItems?.last?.menu = makeSortMenu()
    }

    /// Applies a list of items, forcing a reconfigure of any row that already
    /// exists so its secondary line refreshes when only the content changed (a
    /// search snippet replacing the modified time, or vice versa) — diffable
    /// alone treats an identical `MyFilesItem` as unchanged and would not redraw.
    private func applyItems(_ items: [MyFilesItem], emptySection: Section, animated: Bool) {
        let previous = dataSource.snapshot()
        let current = Set(previous.itemIdentifiers)
        var snapshot = NSDiffableDataSourceSnapshot<Section, MyFilesItem>()
        snapshot.appendSections([items.isEmpty ? emptySection : .main])
        snapshot.appendItems(items)
        let overlapping = items.filter { current.contains($0) }
        if !overlapping.isEmpty { snapshot.reconfigureItems(overlapping) }
        let animateRows = animated && !items.isEmpty && previous.sectionIdentifiers == [.main]
        dataSource.apply(snapshot, animatingDifferences: animateRows) { [weak self] in
            self?.applySelectionHighlight()
        }
    }

    /// Marks freshly shared-in documents so their rows show a quiet accent dot,
    /// then reloads to surface them. Called by the drain on foreground.
    func markNewlyArrived(_ urls: [URL]) {
        newlyArrivedURLs.formUnion(urls.map { $0.standardizedFileURL })
        guard isViewLoaded else { return }
        if let search = navigationItem.searchController, search.isActive {
            updateSearchResults(for: search)
        } else {
            reload(animated: view.window != nil)
        }
    }

    /// Clears the arrival dot on `url` (the user opened it) and reconfigures that
    /// one row, leaving the rest of the list untouched.
    func clearArrivedMarker(for url: URL) {
        guard newlyArrivedURLs.remove(url.standardizedFileURL) != nil else { return }
        var snapshot = dataSource.snapshot()
        guard let item = snapshot.itemIdentifiers.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else { return }
        snapshot.reconfigureItems([item])
        dataSource.apply(snapshot, animatingDifferences: true)
    }

    @objc private func accentDidChange() {
        view.tintColor = accent
        reload(animated: false)
    }

    @objc private func pullToRefresh() {
        reload(animated: true)
        collectionView.refreshControl?.endRefreshing()
    }

    // MARK: - Menus (built in MyFilesViewController+Actions)

    func makeAddMenu() -> UIMenu {
        UIMenu(children: [
            UIAction(title: NSLocalizedString("New Document", comment: ""), image: UIImage(systemName: "doc.badge.plus")) { [weak self] _ in self?.createDocument() },
            UIAction(title: NSLocalizedString("New Folder", comment: ""), image: UIImage(systemName: "folder.badge.plus")) { [weak self] _ in self?.promptNewFolder() },
            UIMenu(options: .displayInline, children: [
                UIAction(title: NSLocalizedString("Import from Files…", comment: ""), image: UIImage(systemName: "square.and.arrow.down")) { [weak self] _ in self?.importFromFiles() }
            ])
        ])
    }

    func makeSortMenu() -> UIMenu {
        let options = MyFilesSort.allCases.map { option in
            UIAction(title: option.title, state: option == sort ? .on : .off) { [weak self] _ in
                guard let self else { return }
                if self.sort == option { self.ascending.toggle() } else { self.sort = option }
                self.reload(animated: true)
            }
        }
        let direction = UIAction(
            title: ascending ? NSLocalizedString("Ascending", comment: "") : NSLocalizedString("Descending", comment: ""),
            image: UIImage(systemName: ascending ? "arrow.up" : "arrow.down")
        ) { [weak self] _ in self?.ascending.toggle(); self?.reload(animated: true) }
        return UIMenu(children: [UIMenu(title: NSLocalizedString("Sort By", comment: ""), options: .displayInline, children: options),
                                 UIMenu(options: .displayInline, children: [direction])])
    }

    func item(at indexPath: IndexPath) -> MyFilesItem? { dataSource.itemIdentifier(for: indexPath) }
}

// MARK: - Search

extension MyFilesViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let trimmed = (searchController.searchBar.text ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Supersede any in-flight search; a cancelled task discards stale results.
        searchTask?.cancel()

        guard !trimmed.isEmpty else {
            // Leaving search: restore the folder listing.
            searchResultMap = nil
            reload(animated: false)
            return
        }

        let root = directory
        searchTask = Task { [weak self] in
            // Debounce: a fresh keystroke cancels this before it runs.
            try? await Task.sleep(nanoseconds: 200_000_000)
            if Task.isCancelled { return }
            // Walk + read files off the main actor so the list stays responsive.
            let results = await Task.detached(priority: .userInitiated) {
                MyFilesSearchEngine().search(trimmed, in: root)
            }.value
            if Task.isCancelled { return }
            self?.applySearchResults(results, query: trimmed)
        }
    }

    private func applySearchResults(_ results: [MyFilesSearchResult], query: String) {
        searchResultMap = Dictionary(results.map { ($0.item.url, $0) }, uniquingKeysWith: { first, _ in first })
        applyItems(results.map(\.item), emptySection: .noResults(query), animated: true)
    }

    /// Secondary line for a row while searching: a content snippet when the hit
    /// was in the document body, otherwise the item's location relative to the
    /// searched folder (so a nested match shows where it lives). Returns nil when
    /// not searching, so the normal subtitle is used.
    private func searchSecondaryText(for item: MyFilesItem) -> String? {
        guard let result = searchResultMap?[item.url] else { return nil }
        if let snippet = result.snippet, !snippet.isEmpty { return snippet }
        let parent = item.url.deletingLastPathComponent()
        guard parent.path != directory.path else { return item.subtitle() }
        let relative = parent.path
            .replacingOccurrences(of: directory.path + "/", with: "")
            .replacingOccurrences(of: "/", with: " \u{203A} ")
        return relative.isEmpty ? item.subtitle() : relative
    }
}
