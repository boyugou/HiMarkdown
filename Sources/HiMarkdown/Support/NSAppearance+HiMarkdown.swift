import AppKit

extension NSAppearance {
    /// Whether this appearance resolves to a dark variant. Centralizes the
    /// `bestMatch(from: [.darkAqua, .aqua])` comparison so the array order and
    /// `== .darkAqua` test (easy to typo) live in one place.
    var isDark: Bool {
        bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Runs `body` with the light (aqua) appearance current, so dynamic colors
    /// (e.g. `labelColor`) resolve to their light values. RTF and DOCX export
    /// use this to bake dark-on-light text regardless of the app's appearance,
    /// since those formats can't carry the dynamic colors.
    static func performAsLightDrawingAppearance<T>(_ body: () -> T) -> T {
        guard let aqua = NSAppearance(named: .aqua) else { return body() }
        var result: T!
        aqua.performAsCurrentDrawingAppearance { result = body() }
        return result
    }
}
