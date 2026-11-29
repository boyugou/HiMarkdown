import Foundation

/// Shorthand for `NSLocalizedString(key, comment: "")`, matching the macOS app's
/// `L()` convention so localized literals read the same across platforms. The
/// key IS the English copy; translations live in `Resources/*.lproj`.
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}
