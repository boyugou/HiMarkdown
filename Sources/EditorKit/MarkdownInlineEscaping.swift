import Foundation
import MarkdownCore

public enum MarkdownInlineEscaping {
    public static func isEscaped(location: Int, in text: String) -> Bool {
        guard location > 0 else {
            return false
        }

        let source = text as NSString
        var slashCount = 0
        var index = location - 1

        // character(at:) compares a UTF-16 unit directly (0x5C = backslash) with
        // no per-character String allocation.
        while index >= 0, source.character(at: index) == 0x5C {
            slashCount += 1
            index -= 1
        }

        return slashCount % 2 == 1
    }
}
