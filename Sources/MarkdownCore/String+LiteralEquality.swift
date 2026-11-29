import Foundation

public extension String {
    /// Compares the actual code units that file contents and TextKit ranges refer to.
    func isLiterallyEqual(to other: String) -> Bool {
        // Native Swift strings have a cheap UTF-8 count. TextKit snapshots can
        // be backed by NSString, whose native count is UTF-16. Its equality
        // implementation can traverse a long common prefix even on an insertion.
        if isContiguousUTF8 && other.isContiguousUTF8 {
            guard utf8.count == other.utf8.count else { return false }
        } else if (self as NSString).length != (other as NSString).length {
            return false
        }
        return (self as NSString).isEqual(to: other)
    }
}
