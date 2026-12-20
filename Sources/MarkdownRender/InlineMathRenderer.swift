import MarkdownCore
import PlatformKit

/// Converts a LaTeX inline-math body into a display `NSAttributedString` using
/// Unicode symbol substitution (see `InlineMathSymbols`) plus super/subscript
/// baseline offsets. This is a single-pass scanner: it walks the body left to
/// right, replacing recognised LaTeX commands and `^`/`_` scripts. Unsupported
/// constructs pass through as their literal characters, so the output is always
/// defined and never loses content.
public enum InlineMathRenderer {
    /// Whether `latex` contains a construct this single-line Unicode pass cannot
    /// render faithfully and that should instead go to MathJax: stacked or
    /// radical layout (`\frac`, `\sqrt`, `\binom`, over/under lines), an inline
    /// environment (`\begin`), or any other letter-command the Unicode symbol
    /// table does not know (`\hat`, `\vec`, `\text`, `\left`, ...) — without this
    /// the Unicode pass would leak the command name as literal text. Plain
    /// symbols and `^`/`_` scripts stay here, where they render crisply and align
    /// on the text baseline without an image. Mirrors the block renderer's
    /// `canRenderScalar` gate so inline and block math fall back consistently.
    public static func requiresRichLayout(_ latex: String) -> Bool {
        let markers = ["\\frac", "\\sqrt", "\\begin", "\\binom", "\\over", "\\underline"]
        if markers.contains(where: { latex.contains($0) }) { return true }
        if containsNestedScriptInGroup(latex) { return true }
        return containsUnknownLetterCommand(latex)
    }

    /// True if a braced super/subscript group itself contains a `^`/`_` script
    /// (`e^{-x^2}`, `x^{a^{b}}`, `x_{i_{j}}`). The single-line pass renders a
    /// group's content character by character and cannot stack a nested script,
    /// so such expressions go to MathJax. A simple group (`x^{2}`, `x_{\alpha}`)
    /// has no inner script and stays on the fast native path. Shared with the
    /// block renderer's `canRenderScalar` gate so inline and block agree.
    static func containsNestedScriptInGroup(_ latex: String) -> Bool {
        let chars = Array(latex)
        var index = 0
        while index < chars.count {
            guard chars[index] == "^" || chars[index] == "_",
                  index + 1 < chars.count, chars[index + 1] == "{" else {
                index += 1
                continue
            }
            let (content, next) = readGroup(chars, from: index + 1)
            if content.contains("^") || content.contains("_") { return true }
            index = next
        }
        return false
    }

    /// True if `latex` has a `\name` letter-command not in the Unicode symbol
    /// table. Non-letter escapes (`\,`, `\{`) are handled by the renderer and do
    /// not count. `frac` never reaches here (caught as a marker above).
    private static func containsUnknownLetterCommand(_ latex: String) -> Bool {
        let chars = Array(latex)
        var index = 0
        while index < chars.count {
            guard chars[index] == "\\" else { index += 1; continue }
            index += 1
            var name = ""
            while index < chars.count, chars[index].isLetter {
                name.append(chars[index])
                index += 1
            }
            // A non-letter escape (`\,`, `\{`, `\ `) yields an empty name and is
            // rendered directly; only a real unknown letter-command forces MathJax.
            if !name.isEmpty, InlineMathSymbols.commands[name] == nil { return true }
        }
        return false
    }

    public static func attributedString(
        forLatex latex: String,
        pointSize: CGFloat,
        color: PlatformColor
    ) -> NSAttributedString {
        let baseFont = PlatformFont.systemFont(ofSize: pointSize)
        let result = NSMutableAttributedString()
        let chars = Array(latex)
        var index = 0

        func appendPlain(_ string: String) {
            result.append(NSAttributedString(string: string, attributes: [.font: baseFont, .foregroundColor: color]))
        }

        while index < chars.count {
            let ch = chars[index]
            switch ch {
            case "\\":
                index = consumeCommand(
                    chars,
                    from: index,
                    into: result,
                    baseFont: baseFont,
                    color: color,
                    pointSize: pointSize
                )
            case "^":
                index = consumeScript(
                    chars,
                    from: index + 1,
                    isSuperscript: true,
                    into: result,
                    baseFont: baseFont,
                    color: color,
                    pointSize: pointSize
                )
            case "_":
                index = consumeScript(
                    chars,
                    from: index + 1,
                    isSuperscript: false,
                    into: result,
                    baseFont: baseFont,
                    color: color,
                    pointSize: pointSize
                )
            case "{", "}":
                index += 1
            default:
                appendPlain(String(ch))
                index += 1
            }
        }
        return result
    }

    /// Handles a `\`-prefixed token starting at `start`. Recognised commands
    /// emit their Unicode glyph; `\frac{a}{b}` emits `a` U+2044 `b`; a
    /// backslash-space is dropped. Returns the index past the consumed token.
    private static func consumeCommand(
        _ chars: [Character], from start: Int,
        into result: NSMutableAttributedString,
        baseFont: PlatformFont, color: PlatformColor, pointSize: CGFloat
    ) -> Int {
        var index = start + 1
        guard index < chars.count else {
            result.append(NSAttributedString(string: "\\", attributes: [.font: baseFont, .foregroundColor: color]))
            return index
        }
        if chars[index] == " " {
            // `\ ` is a forced inter-word space, not a no-op.
            result.append(NSAttributedString(string: " ", attributes: [.font: baseFont, .foregroundColor: color]))
            return index + 1
        }
        var name = ""
        while index < chars.count, chars[index].isLetter {
            name.append(chars[index])
            index += 1
        }
        if name.isEmpty {
            let symbol = chars[index]
            // Spacing macros (`\,` `\;` `\:` `\!` `\ `) adjust horizontal space;
            // rendering them as the literal punctuation (`,` `;` `:` `!`) is wrong.
            // Map them to an approximate Unicode space; the negative `\!` emits
            // nothing.
            if let spacing = Self.spacingMacro(symbol) {
                if !spacing.isEmpty {
                    result.append(NSAttributedString(
                        string: spacing,
                        attributes: [.font: baseFont, .foregroundColor: color]
                    ))
                }
                return index + 1
            }
            // Escaped non-letter such as `\{`; emit it literally without the backslash.
            result.append(NSAttributedString(
                string: String(symbol),
                attributes: [.font: baseFont, .foregroundColor: color]
            ))
            return index + 1
        }
        if name == "frac" {
            let (numerator, afterNum) = readGroup(chars, from: index)
            let (denominator, afterDen) = readGroup(chars, from: afterNum)
            let body = numerator + "\u{2044}" + denominator
            result.append(NSAttributedString(string: body, attributes: [.font: baseFont, .foregroundColor: color]))
            return afterDen
        }
        if let glyph = InlineMathSymbols.commands[name] {
            result.append(NSAttributedString(string: glyph, attributes: [.font: baseFont, .foregroundColor: color]))
        } else {
            // Unknown command: pass through verbatim including the backslash.
            result.append(NSAttributedString(
                string: "\\" + name,
                attributes: [.font: baseFont, .foregroundColor: color]
            ))
        }
        return index
    }

    /// Renders a super/subscript whose operand begins at `start`: either a
    /// braced group or a single token. Characters with a Unicode script form
    /// are substituted; the rest fall back to a smaller, baseline-offset font.
    private static func consumeScript(
        _ chars: [Character], from start: Int, isSuperscript: Bool,
        into result: NSMutableAttributedString,
        baseFont: PlatformFont, color: PlatformColor, pointSize: CGFloat
    ) -> Int {
        let operand: String
        let next: Int
        if start < chars.count, chars[start] == "{" {
            (operand, next) = readGroup(chars, from: start)
        } else if start < chars.count, chars[start] == "\\" {
            // The script operand is itself a command, e.g. `^\infty` or
            // `_\alpha`. Resolve it to its glyph so the symbol (not the literal
            // `\name`) is what gets the script offset; an unknown command falls
            // back to its verbatim spelling.
            var cursor = start + 1
            var name = ""
            while cursor < chars.count, chars[cursor].isLetter {
                name.append(chars[cursor])
                cursor += 1
            }
            if name.isEmpty, cursor < chars.count {
                // Escaped non-letter operand such as `^\{`.
                operand = String(chars[cursor])
                next = cursor + 1
            } else {
                operand = InlineMathSymbols.commands[name] ?? ("\\" + name)
                next = cursor
            }
        } else if start < chars.count {
            (operand, next) = (String(chars[start]), start + 1)
        } else {
            (operand, next) = ("", start)
        }

        let table = isSuperscript ? InlineMathSymbols.superscripts : InlineMathSymbols.subscripts
        let scriptFont = PlatformFont.systemFont(ofSize: pointSize * 0.7)
        let offset = isSuperscript ? pointSize * 0.35 : pointSize * -0.18

        // A braced group operand (`^{i\pi}`) is read verbatim, so resolve any
        // `\name` macros inside it to their glyphs first — otherwise the per-
        // character pass below emits a literal backslash spelling (`i\pi`)
        // instead of the symbol (`iπ`). The single-command and single-character
        // operands above are already resolved, so this is a no-op for them.
        // Choose ONE strategy for the whole script run. A char with a Unicode
        // super/subscript form (`2`→`²`) renders at full base size with no offset;
        // a char without one renders at 0.7x with a baseline offset. Mixing the
        // two within a single braced script (`x^{2k}`: `²` full-size, `k` shrunk
        // and raised) misaligns them, so only use the Unicode forms when EVERY
        // character has one; otherwise render the whole run with the offset font.
        let resolved = resolvingCommands(in: operand)
        let allHaveUnicodeForm = !resolved.isEmpty && resolved.allSatisfy { table[$0] != nil }
        for character in resolved {
            if allHaveUnicodeForm, let mapped = table[character] {
                result.append(NSAttributedString(
                    string: String(mapped),
                    attributes: [.font: baseFont, .foregroundColor: color]
                ))
            } else {
                result.append(NSAttributedString(string: String(character), attributes: [
                    .font: scriptFont,
                    .foregroundColor: color,
                    .baselineOffset: offset
                ]))
            }
        }
        return next
    }

    /// Resolves `\name` letter-commands inside a script group's content to their
    /// glyphs (`i\pi` -> `iπ`), so a macro nested in a braced super/subscript
    /// renders as its symbol rather than a literal backslash spelling. Unknown
    /// commands keep their verbatim spelling; a non-letter escape (`\{`) keeps the
    /// escaped character. A no-op when the content has no backslash.
    private static func resolvingCommands(in operand: String) -> String {
        guard operand.contains("\\") else { return operand }
        let chars = Array(operand)
        var result = ""
        var index = 0
        while index < chars.count {
            guard chars[index] == "\\" else {
                result.append(chars[index])
                index += 1
                continue
            }
            var cursor = index + 1
            var name = ""
            while cursor < chars.count, chars[cursor].isLetter {
                name.append(chars[cursor])
                cursor += 1
            }
            if name.isEmpty {
                if cursor < chars.count { result.append(chars[cursor]) }
                index = cursor + 1
            } else {
                result.append(InlineMathSymbols.commands[name] ?? ("\\" + name))
                index = cursor
            }
        }
        return result
    }

    /// Maps a backslash spacing macro's trailing symbol to the Unicode space it
    /// approximates, or `nil` if the symbol is not a spacing macro (so the caller
    /// emits it literally, as for `\{`). `\!` is a negative thin space and maps to
    /// the empty string (emit nothing).
    private static func spacingMacro(_ symbol: Character) -> String? {
        switch symbol {
        case ",": return "\u{2009}"   // thin space
        case ":", ">": return "\u{2005}"   // four-per-em (medium) space
        case ";": return "\u{2004}"   // three-per-em (thick) space
        case "!": return ""           // negative thin space
        default: return nil
        }
    }

    /// Reads a `{...}` group starting at `start` (which must index the `{`),
    /// returning the brace-stripped contents and the index past the closing
    /// `}`. Tracks brace depth so nested groups are consumed correctly. If
    /// `start` is not a brace, returns an empty group at `start`.
    private static func readGroup(_ chars: [Character], from start: Int) -> (String, Int) {
        guard start < chars.count, chars[start] == "{" else {
            return ("", start)
        }
        var depth = 0
        var index = start
        var content = ""
        while index < chars.count {
            let ch = chars[index]
            if ch == "{" {
                depth += 1
                if depth > 1 { content.append(ch) }
            } else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    return (content, index + 1)
                }
                content.append(ch)
            } else {
                content.append(ch)
            }
            index += 1
        }
        return (content, index)
    }
}
