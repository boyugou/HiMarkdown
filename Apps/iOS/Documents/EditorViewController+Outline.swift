import UIKit

/// The document outline panel beside the editor: a heading navigator that
/// scrolls the text view. On a regular width it slides in as a trailing panel
/// (so it can sit alongside the My Files sidebar on a large iPad). An iPad column that
/// is too narrow for the panel shows it as a popover, and an iPhone as a sheet. The
/// toggle lives on the editor's nav bar.
extension EditorViewController {
    private var outlinePanelWidth: CGFloat { 272 }

    /// An iPad Files sidebar can narrow the editor column without changing
    /// its size class. Leave at least a phone-width column for the document.
    private var canShowInlineOutline: Bool {
        traitCollection.horizontalSizeClass == .regular
            && view.safeAreaLayoutGuide.layoutFrame.width >= outlinePanelWidth + 320
    }

    /// Whether the inline (regular-width) outline panel is currently open.
    var isOutlineInlineShown: Bool { (outlineWidthConstraint?.constant ?? 0) > 0 }

    func toggleOutline() {
        if !canShowInlineOutline {
            presentOutline()
        } else if isOutlineInlineShown {
            hideOutlinePanel(animated: true)
        } else {
            showOutlinePanel(animated: true)
        }
    }

    func showOutlinePanel(animated: Bool) {
        wantsInlineOutline = true
        setOutlinePanelVisible(true, animated: animated)
    }

    func hideOutlinePanel(animated: Bool) {
        wantsInlineOutline = false
        setOutlinePanelVisible(false, animated: animated)
    }

    /// Keep the wide-window preference while the compact layout uses a sheet.
    func adaptOutlineToWindow(restoringPreference: Bool = false) {
        guard view.bounds.width > 0 else { return }
        let inline = canShowInlineOutline
        guard restoringPreference || inline != lastOutlineInlineAvailability else { return }
        lastOutlineInlineAvailability = inline
        if inline, let sheet = presentedOutline, !sheet.isBeingDismissed,
           sheet.navigationController?.isBeingDismissed == false {
            sheet.dismiss(animated: false)
            wantsInlineOutline = true
        }
        setOutlinePanelVisible(inline && wantsInlineOutline, animated: false)
    }

    private func setOutlinePanelVisible(_ visible: Bool, animated: Bool) {
        guard visible != isOutlineInlineShown else { return }
        if visible { ensureOutlinePanel() }
        view.layoutIfNeeded()
        outlineWidthConstraint?.constant = visible ? outlinePanelWidth : 0
        outlineContainer?.accessibilityElementsHidden = !visible
        if visible { refreshOutline() }
        let settle = { self.view.layoutIfNeeded() }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { settle(); return }
        if visible {
            UIView.animate(
                withDuration: 0.3,
                delay: 0,
                usingSpringWithDamping: 0.92,
                initialSpringVelocity: 0.2,
                options: [.curveEaseOut]
            ) { settle() }
        } else {
            UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseIn]) { settle() }
        }
    }

    /// Rebuilds the outline entries and the active-heading mark, but only while a
    /// panel (inline or sheet) is actually on screen.
    func refreshOutlineIfVisible() {
        guard isOutlineInlineShown || presentedOutline != nil else { return }
        refreshOutline()
    }

    func refreshOutline() {
        let outline = controller.parseCache.outline()
        let location = controller.outlineLocation
        if isOutlineInlineShown { outlineVC?.update(outline: outline, activeLocation: location) }
        presentedOutline?.update(outline: outline, activeLocation: location)
    }

    // MARK: - Inline panel (regular width)

    private func ensureOutlinePanel() {
        guard outlineContainer == nil else { return }

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        // The outline ends above the keyboard, and its color goes on below it.
        container.backgroundColor = .systemBackground
        container.clipsToBounds = true
        view.addSubview(container)

        let separator = UIView()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.backgroundColor = .separator
        container.addSubview(separator)

        let outline = DocumentOutlineViewController()
        outline.onSelect = { [weak self] location in self?.controller.scrollToSourceLocation(location) }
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
            // Every row must remain reachable while the docked keyboard is up.
            outline.view.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            outline.view.widthAnchor.constraint(equalToConstant: outlinePanelWidth - hairline)
        ])

        view.keyboardLayoutGuide.usesBottomSafeArea = false
        outlineContainer = container
        outlineVC = outline
    }

    // MARK: - Popover and sheet

    private var presentedOutline: DocumentOutlineViewController? {
        (presentedViewController as? UINavigationController)?.viewControllers.first as? DocumentOutlineViewController
    }

    private func presentOutline() {
        let outline = DocumentOutlineViewController()
        outline.onSelect = { [weak self] location in
            self?.dismiss(animated: true) { self?.controller.scrollToSourceLocation(location) }
        }
        let nav = UINavigationController(rootViewController: outline)
        nav.overrideUserInterfaceStyle = EditorPreferenceStore.selectedThemeInterfaceStyle
        let sheet: UISheetPresentationController?
        if traitCollection.horizontalSizeClass == .regular {
            nav.modalPresentationStyle = .popover
            nav.preferredContentSize = CGSize(width: 340, height: 460)
            nav.popoverPresentationController?.barButtonItem = outlineBarButton
            // In case the window becomes narrow meanwhile.
            sheet = nav.popoverPresentationController?.adaptiveSheetPresentationController
        } else {
            outline.navigationItem.rightBarButtonItem = UIBarButtonItem(
                systemItem: .done,
                primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }
            )
            sheet = nav.sheetPresentationController
        }
        if let sheet {
            sheet.detents = [.medium(), .large()]
            if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
                sheet.selectedDetentIdentifier = .large
            }
            sheet.prefersGrabberVisible = true
        }
        outline.loadViewIfNeeded()
        outline.update(outline: controller.parseCache.outline(), activeLocation: controller.outlineLocation)
        present(nav, animated: true)
    }
}
