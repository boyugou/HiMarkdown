import Foundation

extension NSString {
    /// True when the UTF-16 unit at `index` is the ASCII `scalar`, bounds-checked.
    ///
    /// Per-position parser scan loops (`parseCodeSpans`, `parseEscapes`,
    /// `parseImages`, `parseInlineMath`, …) test one character at a time across
    /// the whole source. `substring(with:)` allocates a fresh `String` per call,
    /// so a single 200 KB inline base64 image destination costs ~200 K
    /// allocations per pass. Comparing the raw UTF-16 unit avoids the allocation.
    @inline(__always)
    func isASCIICharacter(_ scalar: Unicode.Scalar, at index: Int) -> Bool {
        index >= 0 && index < length && character(at: index) == UInt16(scalar.value)
    }
}
