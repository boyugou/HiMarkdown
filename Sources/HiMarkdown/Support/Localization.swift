import Foundation

/// Localizes a UI string from the package's `.lproj` tables.
///
/// The English source string is used as the lookup key. The `en` localization
/// needs no entries because a missing key falls back to the key itself; every
/// additional language ships its own `Localizable.strings` table with the same
/// English keys. The active language follows the system / per-app language
/// setting, so adding another supported language should mean adding another
/// `.lproj` plus advertising it in `CFBundleLocalizations`, not changing this
/// helper.
///
/// The lookup goes through ``localizationBundle``, the executable target's
/// SwiftPM resource bundle located via ``VendoredResource/resourceBundle()``
/// rather than the generated `Bundle.module`, which traps at first use in the
/// packaged app. Returning the key unchanged when no bundle is found keeps the
/// app running in any context.
func L(_ key: String) -> String {
    guard let bundle = localizationBundle else { return key }
    return bundle.localizedString(forKey: key, value: key, table: nil)
}

/// The `Bundle` carrying the `.lproj` localization tables, resolved once.
///
/// `nil` only if the resource bundle can't be located, in which case
/// ``L(_:)`` falls back to the English key.
private let localizationBundle: Bundle? = VendoredResource.resourceBundle()
