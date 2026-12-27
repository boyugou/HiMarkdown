import EditorKit
import PlatformKit
import UIKit

/// The list of pages and headings at the caret while `[[` is written. A tap writes a name,
/// and so does Return. On a hardware keyboard the arrow keys move through the list and
/// Escape closes it.
@MainActor
final class WikilinkNameList: NSObject, UITableViewDataSource, UITableViewDelegate {
    private static let rowsAtOnce = 4.5
    private static let width: CGFloat = 340
    private static let cell = "name"

    let completion = MarkdownWikilinkCompletion()
    private unowned let editor: MarkdownEditorController
    private var panel: WikilinkNamePanel?
    private var shown: [MarkdownWikilinkSuggestion] = []
    /// The list stays above the line while it gets shorter.
    private var isAbove = false

    private var textView: MarkdownTextView { editor.textView }

    init(editor: MarkdownEditorController) {
        self.editor = editor
        super.init()
        completion.onChange = { [weak self] in self?.refresh() }
    }

    /// While an input method composes, the text is not final and the list waits.
    func update(isWriting: Bool) {
        guard textView.markedTextRange == nil else { return }
        let caret = textView.selectedRange, text = textView.textStorage.mutableString
        guard caret.length == 0, textView.isFirstResponder else { return completion.close() }
        // This runs with every key, so what is quick to find out comes first.
        let brackets = isWriting ? MarkdownWikilinkBrackets.edit(in: text, caret: caret.location) : nil
        if brackets != nil || isWriting && MarkdownWikilinkDraft(in: text, caret: caret.location) != nil {
            guard editor.typingRegion(at: caret.location) == nil,
                  !editor.locationIsInLeadingFrontMatter(caret.location, in: editor.source)
            else { return completion.close() }
        }
        if let brackets { editor.apply(brackets) }
        completion.update(source: text, caret: textView.selectedRange.location, isWriting: isWriting)
    }

    @discardableResult
    func choose(_ index: Int? = nil) -> Bool {
        guard textView.markedTextRange == nil, let edit = completion.edit(choosing: index) else { return false }
        completion.close()
        editor.apply(edit)
        return true
    }

    private func press(_ key: String) {
        switch key {
        case UIKeyCommand.inputDownArrow: completion.moveSelection(by: 1)
        case UIKeyCommand.inputUpArrow: completion.moveSelection(by: -1)
        default: completion.dismiss()
        }
    }

    private func refresh() {
        guard !completion.suggestions.isEmpty, let page = textView.superview else { return hide() }
        let panel = panel ?? makePanel(over: page), isNew = shown != completion.suggestions
        shown = completion.suggestions
        textView.onNameListKey = { [weak self] in self?.press($0) }
        if isNew { panel.table.reloadData() }
        place()
        panel.table.selectRow(
            at: IndexPath(row: completion.selection, section: 0), animated: false, scrollPosition: isNew ? .top : .none
        )
        if !isNew { panel.table.scrollToNearestSelectedRow(at: .none, animated: false) }
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(
                notification: .announcement,
                argument: spoken(completion.suggestions[completion.selection])
            )
        }
    }

    private func makePanel(over page: UIView) -> WikilinkNamePanel {
        let panel = WikilinkNamePanel()
        panel.table.register(UITableViewCell.self, forCellReuseIdentifier: Self.cell)
        panel.table.dataSource = self
        panel.table.delegate = self
        page.addSubview(panel)
        self.panel = panel
        return panel
    }

    private func hide() {
        panel?.removeFromSuperview()
        panel = nil
        shown = []
        isAbove = false
        textView.onNameListKey = nil
    }

    /// Puts the list below the line where the name starts, or above it where the keyboard
    /// leaves more room.
    func place() {
        guard let panel, let page = panel.superview, let location = completion.location,
              let start = textView.position(from: textView.beginningOfDocument, offset: location) else { return }
        let line = page.convert(textView.caretRect(for: start), from: textView)
        let insets = textView.adjustedContentInset
        let room = textView.frame.inset(by: UIEdgeInsets(
            top: insets.top + Spacing.xSmall, left: Spacing.medium,
            bottom: insets.bottom + Spacing.xSmall, right: Spacing.medium
        ))
        panel.isHidden = line.maxY < room.minY || line.minY > room.maxY
        guard !panel.isHidden, room.width > 0 else { return }
        panel.bounds.size.width = min(room.width, Self.width)
        let wanted = panel.height(showing: Self.rowsAtOnce)
        let below = room.maxY - line.maxY - Spacing.xSmall, above = line.minY - room.minY - Spacing.xSmall
        isAbove = isAbove || below < wanted && above > below
        let height = min(wanted, max(isAbove ? above : below, 0))
        panel.frame = CGRect(
            x: max(room.minX, min(line.minX - WikilinkNamePanel.textInset, room.maxX - panel.bounds.width)),
            y: isAbove ? line.minY - Spacing.xSmall - height : line.maxY + Spacing.xSmall,
            width: panel.bounds.width, height: height
        )
        panel.layoutIfNeeded()
    }

    // MARK: - Rows

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { shown.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.cell, for: indexPath)
        let suggestion = shown[indexPath.row]
        var content = UIListContentConfiguration.cell()
        content.attributedText = title(of: suggestion)
        content.textProperties.numberOfLines = 1
        content.textProperties.lineBreakMode = .byTruncatingMiddle
        content.secondaryText = suggestion.folders.isEmpty ? nil : suggestion.folders.joined(separator: " › ")
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 1
        content.secondaryTextProperties.lineBreakMode = .byTruncatingHead
        content.textToSecondaryTextVerticalPadding = Spacing.xxSmall
        content.directionalLayoutMargins = .init(
            top: Spacing.medium,
            leading: WikilinkNamePanel.textInset + CGFloat((suggestion.headingLevel ?? 1) - 1) * Spacing.large,
            bottom: Spacing.medium, trailing: WikilinkNamePanel.textInset
        )
        cell.contentConfiguration = content
        cell.accessibilityLabel = spoken(suggestion)
        cell.configurationUpdateHandler = { cell, state in
            var background = UIBackgroundConfiguration.clear()
            background.cornerRadius = CornerRadius.panel
            background.backgroundInsets = .init(
                top: 0, leading: Spacing.xSmall, bottom: 0, trailing: Spacing.xSmall
            )
            background.backgroundColor = state.isSelected || state.isHighlighted ? .tertiarySystemFill : .clear
            cell.backgroundConfiguration = background
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { choose(indexPath.row) }

    /// The part that was typed is bold.
    private func title(of suggestion: MarkdownWikilinkSuggestion) -> NSAttributedString {
        let body = UIFont.preferredFont(forTextStyle: .body)
        let title = NSMutableAttributedString(string: suggestion.title, attributes: [.font: body])
        let query = completion.query, typed = query.split(separator: "/").last.map(String.init) ?? query
        if let match = MarkdownOutline.matchRange(in: suggestion.title, query: typed) {
            title.addAttribute(
                .font, value: UIFont.systemFont(ofSize: body.pointSize, weight: .semibold),
                range: NSRange(match, in: suggestion.title)
            )
        }
        return title
    }

    private func spoken(_ suggestion: MarkdownWikilinkSuggestion) -> String {
        ([suggestion.title] + suggestion.folders.suffix(1)).joined(separator: ", ")
    }
}

/// A card that floats over the page.
private final class WikilinkNamePanel: UIView {
    static let textInset = Spacing.xLarge
    let table = UITableView(frame: .zero, style: .plain)

    init() {
        super.init(frame: .zero)
        let isOpaque = UIAccessibility.isReduceTransparencyEnabled
        let card = UIVisualEffectView(effect: isOpaque ? nil : UIBlurEffect(style: .systemThickMaterial))
        card.contentView.backgroundColor = isOpaque ? .secondarySystemBackground : nil
        card.layer.cornerRadius = CornerRadius.card
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(card)
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.contentInset = .init(top: Spacing.xSmall, left: 0, bottom: Spacing.xSmall, right: 0)
        table.contentInsetAdjustmentBehavior = .never
        table.insetsContentViewsToSafeArea = false
        table.alwaysBounceVertical = false
        table.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        table.accessibilityIdentifier = "editor.names"
        card.contentView.addSubview(table)
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 4)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: CornerRadius.card).cgPath
    }

    /// As high as its rows, or as `count` of them when there are more.
    func height(showing count: Double) -> CGFloat {
        table.frame.size.width = bounds.width
        table.layoutIfNeeded()
        let rows = table.numberOfRows(inSection: 0), whole = Int(count)
        guard rows > 0 else { return 0 }
        let last = table.rectForRow(at: IndexPath(row: min(rows, whole) - 1, section: 0))
        let part = rows > whole
            ? table.rectForRow(at: IndexPath(row: whole, section: 0)).height * (count - Double(whole))
            : 0
        return last.maxY + part + table.contentInset.top + (rows > whole ? 0 : table.contentInset.bottom)
    }
}
