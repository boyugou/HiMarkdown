import UIKit

/// The document outline panel beside the editor: a heading navigator that
/// scrolls the text view. On a regular width it slides in as a trailing panel
/// (so it can sit alongside the My Files sidebar on a large iPad); on a compact
/// width it presents as a sheet. The toggle lives on the editor's nav bar.
extension EditorViewController {
    private var outlinePanelWidth: CGFloat { 272 }

    /// Whether the inline (regular-width) outline panel is currently open.
    var isOutlineInlineShown: Bool { (outlineWidthConstraint?.constant ?? 0) > 0 }

    func toggleOutline() {
        if traitCollection.horizontalSizeClass == .compact {
            presentOutlineSheet()
        } else if isOutlineInlineShown {
            hideOutlinePanel(animated: true)
        } else {
            showOutlinePanel(animated: true)
        }
    }

    func showOutlinePanel(animated: Bool) {
        ensureOutlinePanel()
        refreshOutline()
        EditorPreferenceStore.outlineVisible = true
        view.layoutIfNeeded()
        outlineWidthConstraint?.constant = outlinePanelWidth
        let settle = { self.view.layoutIfNeeded() }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { settle(); return }
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0.2, options: [.curveEaseOut]) { settle() }
    }

    func hideOutlinePanel(animated: Bool) {
        EditorPreferenceStore.outlineVisible = false
        guard outlineContainer != nil else { return }
        view.layoutIfNeeded()
        outlineWidthConstraint?.constant = 0
        let settle = { self.view.layoutIfNeeded() }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { settle(); return }
        UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseIn]) { settle() }
    }

    /// Rebuilds the outline entries and the active-heading mark, but only while a
    /// panel (inline or sheet) is actually on screen.
    func refreshOutlineIfVisible() {
        guard isOutlineInlineShown || presentedOutline != nil else { return }
        refreshOutline()
    }

    func refreshOutline() {
        let outline = controller.parseCache.outline()
        let caret = controller.caretLocation
        outlineVC?.update(outline: outline, activeLocation: caret)
        presentedOutline?.update(outline: outline, activeLocation: caret)
    }

    // MARK: - Inline panel (regular width)

    private func ensureOutlinePanel() {
        guard outlineContainer == nil else { return }

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.backgroundColor = .secondarySystemBackground
        container.clipsToBounds = true
        view.addSubview(container)

        let separator = UIView()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.backgroundColor = .separator
        container.addSubview(separator)

        let outline = DocumentOutlineViewController()
        outline.onSelect = { [weak self] location in self?.controller.scrollToOutline(location: location) }
        addChild(outline)
        outline.view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(outline.view)
        outline.didMove(toParent: self)

        let width = container.widthAnchor.constraint(equalToConstant: 0)
        outlineWidthConstraint = width
        // Re-pin the text view to the panel's leading edge; the panel grows from
        // zero width to slide in.
        textTrailingConstraint?.isActive = false
        let hairline = 1.0 / max(1, traitCollection.displayScale)
        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            container.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            container.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            width,
            controller.textView.trailingAnchor.constraint(equalTo: container.leadingAnchor),

            separator.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            separator.topAnchor.constraint(equalTo: container.topAnchor),
            separator.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            separator.widthAnchor.constraint(equalToConstant: hairline),

            // Fixed content width so the outline doesn't reflow during the slide;
            // the container's clip reveals it left-to-right. No trailing pin (it
            // would fight the zero-width container).
            outline.view.leadingAnchor.constraint(equalTo: separator.trailingAnchor),
            outline.view.topAnchor.constraint(equalTo: container.topAnchor),
            outline.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            outline.view.widthAnchor.constraint(equalToConstant: outlinePanelWidth - hairline)
        ])

        outlineContainer = container
        outlineVC = outline
    }

    // MARK: - Sheet (compact width)

    private var presentedOutline: DocumentOutlineViewController? {
        (presentedViewController as? UINavigationController)?.viewControllers.first as? DocumentOutlineViewController
    }

    private func presentOutlineSheet() {
        let outline = DocumentOutlineViewController()
        outline.onSelect = { [weak self] location in
            self?.dismiss(animated: true) { self?.controller.scrollToOutline(location: location) }
        }
        outline.navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }
        )
        let nav = UINavigationController(rootViewController: outline)
        nav.overrideUserInterfaceStyle = EditorPreferenceStore.selectedThemeInterfaceStyle
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(nav, animated: true) { [weak self] in
            guard let self else { return }
            outline.update(outline: self.controller.parseCache.outline(), activeLocation: self.controller.caretLocation)
        }
    }
}
