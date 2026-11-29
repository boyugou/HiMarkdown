import AppKit
import SwiftUI

/// The clickable window-title control that lives in the toolbar's centered
/// (`.principal`) region and renames the file in place.
///
/// This app's editor window uses a unified title-bar + toolbar (a
/// `NavigationSplitView`), so the document title is the toolbar's centered
/// principal item, not the plain system window title. A titlebar *accessory*
/// would land as a strip below that unified bar; the principal toolbar slot is
/// the region where the centered title actually sits, so the rename control
/// lives there.
///
/// The control shows the title as a label pixel-matched to the system title's
/// typography (`NSFont.titleBarFont` in `.labelColor`, dimming to
/// `.secondaryLabelColor` when the window resigns key). A single click morphs
/// the label into an editable `NSTextField` seeded with the current title (base
/// name selected); Return or losing focus commits, Escape cancels. Commit posts
/// `.renameHiMarkdownDocument` so the SwiftUI layer runs the real rename
/// (security scope, tab re-point, tree refresh, error alert) — this view never
/// touches the file system itself.
///
/// The gesture is disabled when there is no represented URL (an untitled draft
/// with nothing on disk to rename yet); the label still shows the derived title
/// so the toolbar's centered slot is never empty.
@MainActor
final class DocumentTitleRenameView: NSView {
    /// The title shown when not renaming.
    var documentTitle: String = "" {
        didSet {
            guard !isRenaming else { return }
            label.stringValue = documentTitle
        }
    }

    /// Whether clicking the title starts an in-place rename. Off for a document
    /// with no file on disk (an untitled draft): there is nothing to rename.
    var isRenameEnabled: Bool = false {
        didSet {
            clickRecognizer.isEnabled = isRenameEnabled
            label.toolTip = isRenameEnabled ? L("Click to rename") : nil
            if !isRenameEnabled, isRenaming { cancelRename() }
        }
    }

    private let label = NSTextField(labelWithString: "")
    private lazy var field: NSTextField = {
        let field = NSTextField()
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = true
        field.backgroundColor = .textBackgroundColor
        field.textColor = .labelColor
        field.alignment = .center
        field.font = NSFont.titleBarFont(ofSize: 0)
        field.lineBreakMode = .byTruncatingMiddle
        field.focusRingType = .default
        field.isHidden = true
        field.delegate = self
        return field
    }()

    private lazy var clickRecognizer = NSClickGestureRecognizer(target: self, action: #selector(handleClick))

    private(set) var isRenaming = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setUp() {
        label.alignment = .center
        label.font = NSFont.titleBarFont(ofSize: 0)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        field.translatesAutoresizingMaskIntoConstraints = false

        addSubview(label)
        addSubview(field)

        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),

            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.centerXAnchor.constraint(equalTo: centerXAnchor),
            field.widthAnchor.constraint(greaterThanOrEqualToConstant: 160),
            field.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
            field.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor)
        ])

        clickRecognizer.isEnabled = isRenameEnabled
        label.addGestureRecognizer(clickRecognizer)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observeWindowKeyState()
        updateLabelColorForKeyState()
    }

    // MARK: - Rename interaction

    @objc private func handleClick() {
        startRename()
    }

    /// Enters in-place rename. A no-op when rename is disabled (an untitled
    /// draft with no file on disk), when the title is empty, or when already
    /// renaming — so neither the click gesture nor a direct call can start an
    /// edit with nothing to rename.
    func startRename() {
        guard isRenameEnabled, !isRenaming, !documentTitle.isEmpty else { return }
        isRenaming = true
        field.stringValue = documentTitle
        field.isHidden = false
        label.isHidden = true

        guard let window else { return }
        window.makeFirstResponder(field)
        // Select the base name (excluding the extension) for quick retyping,
        // matching the sidebar rename prompt's selection.
        let baseLength = (documentTitle as NSString).deletingPathExtension.count
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: baseLength)
    }

    /// Commits the field's current text as a rename when it differs from the
    /// current title, then returns to the label. An empty or unchanged name is
    /// a silent no-op (nothing to rename); the actual file mutation and any
    /// error alert happen in the SwiftUI layer that observes the post.
    func commitRename() {
        guard isRenaming else { return }
        let entered = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        finishRename()
        guard !entered.isEmpty, entered != documentTitle else { return }
        NotificationCenter.default.post(
            name: .renameHiMarkdownDocument,
            object: entered,
            userInfo: window.map { [RenameNotificationKey.window: $0] }
        )
    }

    func cancelRename() {
        guard isRenaming else { return }
        finishRename()
    }

    private func finishRename() {
        isRenaming = false
        field.isHidden = true
        label.isHidden = false
        label.stringValue = documentTitle
        if window?.firstResponder === field.currentEditor() {
            window?.makeFirstResponder(nil)
        }
    }

    // MARK: - Test seam

    /// The edit field's text. Settable so state-level tests can seed a new name
    /// without a live field editor, then exercise `commitRename()`.
    var editingFieldText: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }

    /// The visible label's current text (the non-renaming title).
    var displayedLabelText: String { label.stringValue }

    /// Whether the control is presenting the editable field (true) or the
    /// static label (false).
    var isPresentingEditField: Bool { !field.isHidden && label.isHidden }

    // MARK: - Key-state dimming

    private func observeWindowKeyState() {
        NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        guard let window else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowKeyStateChanged), name: name, object: window
            )
        }
    }

    @objc private func windowKeyStateChanged() {
        updateLabelColorForKeyState()
    }

    private func updateLabelColorForKeyState() {
        let isKey = window?.isKeyWindow ?? true
        label.textColor = isKey ? .labelColor : .secondaryLabelColor
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}

extension DocumentTitleRenameView: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ obj: Notification) {
        guard isRenaming else { return }
        // Distinguish Escape (cancel) from Return / focus loss (commit) via the
        // movement code the field editor reports.
        let movement = (obj.userInfo?["NSTextMovement"] as? Int).flatMap(NSTextMovement.init(rawValue:))
        if movement == .cancel {
            cancelRename()
        } else {
            commitRename()
        }
    }
}

/// Hosts ``DocumentTitleRenameView`` in a SwiftUI `.principal` toolbar item so
/// the clickable title sits in the toolbar's centered region, replacing the
/// plain `.navigationTitle` text.
struct DocumentTitleRenameToolbarItem: NSViewRepresentable {
    let title: String
    /// True when the document has a file on disk to rename.
    let canRename: Bool

    func makeNSView(context: Context) -> DocumentTitleRenameView {
        let view = DocumentTitleRenameView()
        view.documentTitle = title
        view.isRenameEnabled = canRename
        return view
    }

    func updateNSView(_ nsView: DocumentTitleRenameView, context: Context) {
        nsView.documentTitle = title
        nsView.isRenameEnabled = canRename
    }
}
