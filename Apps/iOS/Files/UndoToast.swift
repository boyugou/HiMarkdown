import PlatformKit
import UIKit

/// A transient "Deleted 'X' — Undo" banner shown after a destructive action so
/// it can be reversed before it is committed. A calm material capsule that
/// slides up from the bottom and auto-dismisses; tapping Undo reverses, letting
/// it expire commits. Honors Reduce Motion.
final class UndoToast: UIView {
    private let onUndo: () -> Void
    private let onExpire: () -> Void
    private var didResolve = false
    private var expiry: DispatchWorkItem?

    private init(message: String, accent: UIColor, onUndo: @escaping () -> Void, onExpire: @escaping () -> Void) {
        self.onUndo = onUndo
        self.onExpire = onExpire
        super.init(frame: .zero)

        let blur = UIVisualEffectView(
            effect: UIAccessibility.isReduceTransparencyEnabled
                ? nil
                : UIBlurEffect(style: .systemThickMaterial)
        )
        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.layer.cornerRadius = CornerRadius.card
        blur.layer.cornerCurve = .continuous
        blur.clipsToBounds = true
        if UIAccessibility.isReduceTransparencyEnabled {
            blur.contentView.backgroundColor = .secondarySystemBackground
        }
        addSubview(blur)

        let label = UILabel()
        label.text = message
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var config = UIButton.Configuration.plain()
        config.title = NSLocalizedString("Undo", comment: "")
        config.baseForegroundColor = accent
        config.contentInsets = .init(
            top: Spacing.small, leading: Spacing.medium, bottom: Spacing.small, trailing: Spacing.medium
        )
        let undoButton = UIButton(
            configuration: config,
            primaryAction: UIAction { [weak self] _ in self?.resolve(undo: true) }
        )
        undoButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        undoButton.setContentHuggingPriority(.required, for: .horizontal)
        // iPad trackpads get the standard hover highlight.
        undoButton.isPointerInteractionEnabled = true

        let stack = UIStackView(arrangedSubviews: [label, undoButton])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = Spacing.small
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = .init(
            top: Spacing.small, leading: Spacing.xLarge, bottom: Spacing.small, trailing: Spacing.medium
        )
        stack.translatesAutoresizingMaskIntoConstraints = false
        blur.contentView.addSubview(stack)

        // A hairline border + soft shadow lift the capsule off the content.
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 6)

        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: blur.contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Presents a toast in `host`, replacing any toast already there.
    static func present(
        in host: UIView,
        message: String,
        accent: UIColor,
        onUndo: @escaping () -> Void,
        onExpire: @escaping () -> Void
    ) {
        host.subviews.compactMap { $0 as? UndoToast }.forEach { $0.resolve(undo: false, animated: false) }

        let toast = UndoToast(message: message, accent: accent, onUndo: onUndo, onExpire: onExpire)
        toast.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(toast)
        NSLayoutConstraint.activate([
            toast.leadingAnchor.constraint(greaterThanOrEqualTo: host.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            toast.trailingAnchor.constraint(lessThanOrEqualTo: host.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            toast.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: host.safeAreaLayoutGuide.bottomAnchor, constant: -16)
        ])

        host.layoutIfNeeded()
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        if !reduceMotion {
            toast.transform = CGAffineTransform(translationX: 0, y: 80)
            toast.alpha = 0
            UIView.animate(
                withDuration: 0.32,
                delay: 0,
                usingSpringWithDamping: 0.84,
                initialSpringVelocity: 0.3,
                options: [.curveEaseOut]
            ) {
                toast.transform = .identity
                toast.alpha = 1
            }
        }

        let expiry = DispatchWorkItem { [weak toast] in toast?.resolve(undo: false) }
        toast.expiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: expiry)
    }

    private func resolve(undo: Bool, animated: Bool = true) {
        guard !didResolve else { return }
        didResolve = true
        expiry?.cancel()
        if undo {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onUndo()
        } else {
            onExpire()
        }
        let remove = { self.removeFromSuperview() }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { remove(); return }
        UIView.animate(withDuration: 0.22, animations: {
            self.alpha = 0
            self.transform = CGAffineTransform(translationX: 0, y: 20)
        }, completion: { _ in remove() })
    }
}
