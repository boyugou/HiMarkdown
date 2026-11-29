import Foundation

/// Counts words with CJK awareness.
///
/// Whitespace-splitting alone miscounts East Asian text, where words are not
/// space-separated: a whole Chinese sentence would count as one word. Instead,
/// each CJK ideograph / kana / Hangul syllable counts as one word, and each
/// whitespace-delimited run that contains a letter or digit counts as one word
/// (so Latin words, including punctuated ones like `hello,`, count once while a
/// run of bare punctuation counts as none). Matches the convention used by
/// mainstream Markdown editors for mixed Latin/CJK text.
public enum WordCount {
    public static func count(in text: String) -> Int {
        var count = 0
        var currentRunHasWordCharacter = false
        for scalar in text.unicodeScalars {
            if isCJK(scalar) {
                count += 1
                currentRunHasWordCharacter = false
            } else if scalar.properties.isWhitespace {
                currentRunHasWordCharacter = false
            } else if CharacterSet.alphanumerics.contains(scalar) {
                if !currentRunHasWordCharacter {
                    count += 1
                    currentRunHasWordCharacter = true
                }
            }
            // Non-alphanumeric, non-whitespace characters (punctuation) neither
            // start a word nor end the current run, so `hello,` stays one word.
        }
        return count
    }

    /// Number of CJK glyphs (ideographs, kana, Hangul) in `text`. Used to weight
    /// reading time, where CJK is read roughly twice as fast per glyph as an
    /// English word is per word.
    public static func cjkCharacterCount(in text: String) -> Int {
        text.unicodeScalars.reduce(into: 0) { total, scalar in
            if isCJK(scalar) { total += 1 }
        }
    }

    /// Whether a scalar is a CJK ideograph, Japanese kana, or Hangul syllable —
    /// scripts written without word spaces, counted one glyph per word.
    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF,    // CJK Unified Ideographs
             0x3400...0x4DBF,    // CJK Extension A
             0x20000...0x2A6DF,  // CJK Extension B
             0x2A700...0x2EBEF,  // CJK Extensions C, D, E, F
             0x2F800...0x2FA1F,  // CJK Compatibility Ideographs Supplement
             0x30000...0x323AF,  // CJK Extensions G, H
             0xF900...0xFAFF,    // CJK Compatibility Ideographs
             0x3040...0x309F,    // Hiragana
             0x30A0...0x30FF,    // Katakana
             0xAC00...0xD7AF:    // Hangul Syllables
            return true
        default:
            return false
        }
    }
}
