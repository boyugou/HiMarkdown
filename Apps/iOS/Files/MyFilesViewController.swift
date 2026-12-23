import UIKit

/// The app's file browser: a list of folders and Markdown documents with create /
/// sort / rename / duplicate / delete / share. The root lists the app's own folder
/// and, above it, the outside files and folders the person opened. One instance per
/// directory; tapping a folder pushes another.
final class MyFilesViewController: UIViewController {
    let directory: URL
    let isRoot: Bool
    let store = MyFilesStore()
    let locations: OutsideLocations
    /// The window's coordinator. UIKit's `splitViewController` is still nil when a file
    /// arrives before the first screen exists, so the root is told by its owner.
    weak var owner: WorkspaceSplitViewController?
    var workspace: WorkspaceSplitViewController? { owner ?? splitViewController as? WorkspaceSplitViewController }

    enum Section: Hashable { case outside, main, emptyFolder, noResults(String) }
    // Internal (not private), so `+MultiSelect.swift` can drive the same
    // collection view and data source rather than duplicating the list.
    var collectionView: UICollectionView!
    var dataSource: UICollectionViewDiffableDataSource<Section, MyFilesItem>!
    private var listRegistration: UICollectionView.CellRegistration<UICollectionViewListCell, MyFilesItem>!
    /// The bottom batch-action bar shown only while selecting; see
    /// `MyFilesViewController+MultiSelect.swift`.
    var selectionToolbar: UIToolbar?
    var isMovingItems = false
    private var folderWatch: FolderChangeWatch?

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
    private var listing: Task<Void, Never>?
    var isSearching: Bool { searchResultMap != nil }

    init(
        directory: URL = MyFilesStore.documentsRoot, title: String? = nil, isRoot: Bool = true,
        locations: OutsideLocations = .shared
    ) {
        self.directory = directory
        self.isRoot = isRoot
        self.locations = locations
        super.init(nibName: nil, bundle: nil)
        self.title = title ?? (isRoot ? NSLocalizedString("My Files", comment: "") : directory.lastPathComponent)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        searchTask?.cancel()
        listing?.cancel()
    }

    /// The top of the tree that this list belongs to: the app's folder, or the outside
    /// folder that the person added.
    var place: (url: URL, name: String) {
        if let folder = locations.location(containing: directory), folder.isFolder {
            return (folder.url, folder.url.lastPathComponent)
        }
        return (MyFilesStore.documentsRoot, NSLocalizedString("My Files", comment: ""))
    }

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
        guard isRoot else { return }
        NotificationCenter.default.addObserver(
            self, selector: #selector(locationsDidChange), name: OutsideLocations.didChange, object: locations
        )
    }

    @objc private func locationsDidChange() { reload(animated: view.window != nil) }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Re-read on every appearance so edits, new docs, Inbox arrivals, and
        // child-folder changes show. While the list stays on screen beside the
        // editor or another app, the watch keeps it current.
        reload(animated: false)
        folderWatch = FolderChangeWatch(directory) { [weak self] in self?.reload(animated: true) }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        folderWatch = nil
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
            if let location = item.outside {
                let remove = UIContextualAction(
                    style: .normal, title: NSLocalizedString("Remove from List", comment: "")
                ) { [weak self] _, _, done in
                    self?.locations.remove(location); done(true)
                }
                return UISwipeActionsConfiguration(actions: [remove])
            }
            let delete = UIContextualAction(style: .destructive, title: NSLocalizedString(
                "Delete",
                comment: ""
            )) { [weak self] _, _, done in
                self?.delete([item]); done(true)
            }
            delete.image = UIImage(systemName: "trash")
            let rename = UIContextualAction(style: .normal, title: NSLocalizedString(
                "Rename",
                comment: ""
            )) { [weak self] _, _, done in
                self?.promptRename(item); done(true)
            }
            rename.image = UIImage(systemName: "pencil")
            rename.backgroundColor = .systemGray
            return UISwipeActionsConfiguration(actions: [delete, rename])
        }
        let layout = UICollectionViewCompositionalLayout { [weak self] _, environment in
            var sectionConfig = config
            // The two parts of the root have names; a plain folder needs none.
            if let sections = self?.dataSource?.snapshot().sectionIdentifiers, sections != [.main] {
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

        listRegistration = UICollectionView
            .CellRegistration<UICollectionViewListCell, MyFilesItem> { [weak self] cell, _, item in
                // The cell's own default differs before and after it joins the list, which
                // made rows grow on the first refresh.
                var content = UIListContentConfiguration.sidebarSubtitleCell()
                content.text = item.displayName
                content.textProperties.numberOfLines = 2
                content.image = UIImage(systemName: item.isDirectory ? "folder.fill" : "doc.text")
                content.imageProperties.tintColor = self?.accent ?? .tintColor
                content.imageProperties.maximumSize = CGSize(width: 28, height: 28)
                content.imageToTextPadding = 12
                content.textProperties.font = .preferredFont(forTextStyle: .body)
                content.secondaryTextProperties.font = .preferredFont(forTextStyle: .caption1)
                content.secondaryTextProperties.color = .secondaryLabel
                self?.configureSubtitle(for: item, in: &content)
                content.textToSecondaryTextVerticalPadding = 2
                cell.contentConfiguration = content
                self?.styleSelection(of: cell)
                if self?.newlyArrivedURLs.contains(item.url.standardizedFileURL) == true, !item.isDirectory {
                    let dot = UIImageView(image: UIImage(
                        systemName: "circle.fill",
                        withConfiguration: UIImage.SymbolConfiguration(pointSize: 9)
                    ))
                    dot.tintColor = self?.accent
                    cell.accessories = [.customView(configuration: .init(
                        customView: dot,
                        placement: .trailing(displayed: .always)
                    ))]
                } else {
                    cell.accessories = item.isDirectory ? [.disclosureIndicator()] : self?.cloudAccessory(item) ?? []
                }
            }
    }

    /// Marks a document that is downloaded when it is opened.
    private func cloudAccessory(_ item: MyFilesItem) -> [UICellAccessory] {
        guard !item.isDownloaded else { return [] }
        let cloud = UIImageView(image: UIImage(
            systemName: "icloud.and.arrow.down",
            withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote)
        ))
        cloud.tintColor = .secondaryLabel
        cloud.accessibilityLabel = NSLocalizedString("Not downloaded", comment: "")
        return [.customView(configuration: .init(customView: cloud, placement: .trailing(displayed: .always)))]
    }

    /// A light wash of the accent marks the open document. The system's solid
    /// fill would hide the accent-colored icon and the date.
    private func styleSelection(of cell: UICollectionViewListCell) {
        cell.automaticallyUpdatesContentConfiguration = false
        cell.automaticallyUpdatesBackgroundConfiguration = false
        cell.configurationUpdateHandler = { [weak self] cell, state in
            var background = cell.defaultBackgroundConfiguration().updated(for: state)
            if state.isSelected || state.isHighlighted, let accent = self?.accent {
                background.backgroundColor = UIColor { traits in
                    accent.resolvedColor(with: traits)
                        .withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.32 : 0.16)
                }
            }
            cell.backgroundConfiguration = background
        }
    }

    private func configureDataSource() {
        dataSource = UICollectionViewDiffableDataSource<
            Section,
            MyFilesItem
        >(collectionView: collectionView) { [weak self] collectionView, indexPath, item in
            guard let self else { return nil }
            return collectionView.dequeueConfiguredReusableCell(
                using: self.listRegistration,
                for: indexPath,
                item: item
            )
        }
        let emptyHeader = UICollectionView.SupplementaryRegistration<MyFilesEmptyView>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            guard let self, let section = dataSource.sectionIdentifier(for: indexPath.section) else { return }
            switch section {
            case .noResults(let query): header.configureNoResults(query: query)
            case .emptyFolder: header.configure(isRoot: isRoot)
            case .main, .outside: break
            }
        }
        let titleHeader = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            var content = UIListContentConfiguration.sidebarHeader()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section) == .outside
                ? NSLocalizedString("Other Locations", comment: "Files and folders outside the app's own folder")
                : Self.ownFolderTitle
            header.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { [weak self] collection, _, indexPath in
            switch self?.dataSource.sectionIdentifier(for: indexPath.section) {
            case .main, .outside:
                collection.dequeueConfiguredReusableSupplementary(using: titleHeader, for: indexPath)
            default:
                collection.dequeueConfiguredReusableSupplementary(using: emptyHeader, for: indexPath)
            }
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

        showBrowsingItems()
        // Select shares the leading edge with Back inside a folder.
        navigationItem.leftItemsSupplementBackButton = true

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

    /// Lists the files again. A list that was never shown has nothing to update: a file
    /// from another app can arrive before the first screen exists.
    func reload(animated: Bool) {
        guard isViewLoaded else { return }
        if refreshSearchIfNeeded() { return }
        searchResultMap = nil
        navigationItem.rightBarButtonItems?.last?.menu = makeSortMenu()
        listing?.cancel()
        guard locations.location(containing: directory) != nil else {
            let items = store.items(in: directory, sort: sort, ascending: ascending)
            applyItems(items, outside: outsideItems, emptySection: .emptyFolder, animated: animated)
            return
        }
        // A sync service may have to fetch the names first.
        listing = Task { [directory, sort, ascending] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try MyFilesStore().contents(of: directory, sort: sort, ascending: ascending) }
            }.value
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let items): applyItems(items, emptySection: .emptyFolder, animated: animated)
            case .failure(let error) where viewIfLoaded?.window != nil: presentError(error)
            case .failure: break
            }
        }
    }

    /// Applies a list of items, forcing a reconfigure of any row that already
    /// exists so its secondary line refreshes when only the content changed (a
    /// search snippet replacing the modified time, or vice versa) — diffable
    /// alone treats an identical `MyFilesItem` as unchanged and would not redraw.
    private func applyItems(
        _ items: [MyFilesItem], outside: [MyFilesItem] = [], emptySection: Section, animated: Bool
    ) {
        let previous = dataSource.snapshot()
        let current = Set(previous.itemIdentifiers)
        var snapshot = NSDiffableDataSourceSnapshot<Section, MyFilesItem>()
        if !outside.isEmpty {
            snapshot.appendSections([.outside])
            snapshot.appendItems(outside)
        }
        if !items.isEmpty || outside.isEmpty {
            snapshot.appendSections([items.isEmpty ? emptySection : .main])
            snapshot.appendItems(items)
        }
        let overlapping = snapshot.itemIdentifiers.filter { current.contains($0) }
        if !overlapping.isEmpty { snapshot.reconfigureItems(overlapping) }
        let animateRows = animated && !items.isEmpty && previous.sectionIdentifiers == snapshot.sectionIdentifiers
        dataSource.apply(snapshot, animatingDifferences: animateRows) { [weak self] in
            self?.applySelectionHighlight()
            self?.updateSelectionToolbarState()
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
        guard newlyArrivedURLs.remove(url.standardizedFileURL) != nil, isViewLoaded else { return }
        var snapshot = dataSource.snapshot()
        guard let item = snapshot.itemIdentifiers
            .first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) else { return }
        snapshot.reconfigureItems([item])
        dataSource.apply(snapshot, animatingDifferences: true)
    }

    @objc private func accentDidChange() {
        view.tintColor = accent
        reload(animated: false)
    }

    // MARK: - Menus (built in MyFilesViewController+Actions)

    func makeAddMenu() -> UIMenu {
        UIMenu(children: [
            UIAction(
                title: NSLocalizedString("New Document", comment: ""),
                image: UIImage(systemName: "doc.badge.plus")
            ) { [weak self] _ in self?.createDocument() },
            UIAction(
                title: NSLocalizedString("New Folder", comment: ""),
                image: UIImage(systemName: "folder.badge.plus")
            ) { [weak self] _ in self?.promptNewFolder() },
            UIMenu(options: .displayInline, children: [
                UIAction(
                    title: NSLocalizedString("Open from Files…", comment: ""),
                    image: UIImage(systemName: "folder")
                ) { [weak self] _ in self?.openFromFiles() }
            ] + (isRoot
                ? [
                    UIAction(
                        title: NSLocalizedString("Add Folder…", comment: "Show an outside folder in the list"),
                        image: UIImage(systemName: "plus.rectangle.on.folder")
                    ) { [weak self] _ in self?.addFolderFromFiles() }
                ]
                : []))
        ])
    }

    func makeSortMenu() -> UIMenu {
        let options = MyFilesSort.allCases.map { option in
            UIAction(title: option.title, state: option == sort ? .on : .off) { [weak self] _ in
                guard let self else { return }
                if self.sort == option {
                    self.ascending.toggle()
                } else {
                    self.sort = option
                    // Names are read from A, dates from today, sizes from the largest.
                    self.ascending = option == .name
                }
                self.reload(animated: true)
            }
        }
        let direction = UIAction(
            title: ascending
                ? NSLocalizedString("Ascending", comment: "")
                : NSLocalizedString("Descending", comment: ""),
            image: UIImage(systemName: ascending ? "arrow.up" : "arrow.down")
        ) { [weak self] _ in self?.ascending.toggle(); self?.reload(animated: true) }
        return UIMenu(children: [
            UIMenu(title: NSLocalizedString("Sort By", comment: ""), options: .displayInline, children: options),
            UIMenu(options: .displayInline, children: [direction])
        ])
    }

    func item(at indexPath: IndexPath) -> MyFilesItem? { dataSource.itemIdentifier(for: indexPath) }

    func openListedDocument(_ url: URL) {
        let query = searchResultMap?[url]?.match?.query
        navigationItem.searchController?.searchBar.searchTextField.resignFirstResponder()
        openEditor(for: url, matching: query)
    }
}

// MARK: - Search

extension MyFilesViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        reload(animated: false)
    }

    /// File changes and returning to My Files refresh the current query too.
    @discardableResult
    func refreshSearchIfNeeded() -> Bool {
        let trimmed = (navigationItem.searchController?.searchBar.text ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        guard !trimmed.isEmpty else {
            searchTask = nil
            return false
        }

        let root = directory, locations = locations, folders = isRoot ? locations.folders : []
        searchTask = Task.detached(priority: .userInitiated) { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
            var roots = [root]
            for folder in folders {
                if let url = try? await locations.url(of: folder) { roots.append(url) }
            }
            let results = MyFilesSearchEngine().search(trimmed, in: roots, isCancelled: { Task.isCancelled })
            await self?.applySearchResults(results, query: trimmed)
        }
        return true
    }

    private func applySearchResults(_ results: [MyFilesSearchResult], query: String) {
        guard !Task.isCancelled else { return }
        searchResultMap = Dictionary(results.map { ($0.item.url, $0) }, uniquingKeysWith: { first, _ in first })
        applyItems(results.map(\.item), emptySection: .noResults(query), animated: true)
    }

    private func configureSubtitle(for item: MyFilesItem, in content: inout UIListContentConfiguration) {
        guard let result = searchResultMap?[item.url] else {
            content.secondaryText = item.outside == nil ? item.subtitle() : item.url.placeDescription
            return
        }
        if let match = result.match {
            content.secondaryTextProperties.numberOfLines = 0
            let snippet = NSMutableAttributedString(string: match.snippet)
            let font = content.secondaryTextProperties.font
            if let range = MyFilesSearchEngine.match(match.query, in: match.snippet),
               let bold = font.fontDescriptor.withSymbolicTraits(.traitBold) {
                snippet.addAttribute(
                    .font,
                    value: UIFont(descriptor: bold, size: 0),
                    range: NSRange(range, in: match.snippet)
                )
            }
            content.secondaryAttributedText = snippet
            return
        }
        let folder = item.url.deletingLastPathComponent()
        let components: [String]
        if isRoot, let outside = locations.folders.first(where: { folder.path(inside: $0.url) != nil }) {
            components = [outside.url.lastPathComponent] + (folder.path(inside: outside.url) ?? [])
        } else {
            components = folder.path(inside: directory) ?? []
        }
        content.secondaryText = components.isEmpty ? item.subtitle() : components.joined(separator: " › ")
    }
}
