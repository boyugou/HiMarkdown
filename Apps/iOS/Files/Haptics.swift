import UIKit

/// Light, consistent haptic cues for file-management actions, so creating,
/// moving, or importing a document lands with a confirming tap. Centralized so
/// the feedback stays uniform across the browser (a destructive action warns; a
/// completed move or import gives a success notification; a create is a quieter
/// selection tick).
enum Haptics {
    static func created() { UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}
