import UIKit

/// VoiceOver custom action: toggles the caret line's task checkbox. The drawn
/// checkbox is an overlay on concealed text and is invisible to accessibility,
/// so without this a VoiceOver user has no way to complete a task item — the
/// glyph cannot be found, let alone activated. Mirrors the macOS
/// `accessibilityCustomActions()` override, adapted to the settable property
/// `UITextView` exposes in place of AppKit's override-point method; the toggle
/// itself is the controller's, reached through `onAccessibilityToggleTask`.
///
/// Computed fresh on every VoiceOver query rather than stored, so the action
/// tracks the caret without the view observing selection changes. The setter is
/// deliberately empty: UIKit assigns to this property during teardown, and
/// accepting the write would let it clear an action this view owns.
extension MarkdownTextView {
    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            guard onAccessibilityToggleTask != nil else { return nil }
            return [UIAccessibilityCustomAction(
                name: NSLocalizedString("Toggle Task Completion", comment: "")
            ) { [weak self] _ in
                self?.onAccessibilityToggleTask?() ?? false
            }]
        }
        set {}
    }
}
