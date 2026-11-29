import Foundation

extension HTMLMarkdownRenderer {
    /// Applies the emphasis hinted by an element's `style` attribute (bold /
    /// italic / underline) to already-rendered Markdown text. Shared between
    /// the inline-element default case and the block container default so a
    /// `<span style="font-weight:bold">` and a `<p style="font-weight:bold">`
    /// produce equivalent emphasis.
    func emphasisWrap(_ text: String, attributes: [String: String]) -> String {
        guard let style = attributes["style"]?.lowercased(), !style.isEmpty else { return text }
        var result = text
        if styleIndicatesBold(style) { result = wrap(result, with: "**") }
        if styleIndicatesItalic(style) { result = wrap(result, with: "*") }
        if styleIndicatesStrikethrough(style) { result = wrap(result, with: "~~") }
        if styleIndicatesHighlight(style) { result = wrap(result, with: "==") }
        if styleIndicatesUnderline(style), !result.isEmpty {
            // `<u>` is on the parser's allow-list, so the round-trip survives.
            result = "<u>\(result)</u>"
        }
        return result
    }

    func styleIndicatesBold(_ style: String) -> Bool {
        // Match `font-weight:bold` or numeric weight >=600. Skip when the
        // declaration explicitly sets normal/lighter so we don't bold by mistake.
        guard let value = inlineStyleValue("font-weight", in: style) else { return false }
        if value == "bold" || value == "bolder" { return true }
        if let weight = Int(value), weight >= 600 { return true }
        return false
    }

    func styleIndicatesItalic(_ style: String) -> Bool {
        guard let value = inlineStyleValue("font-style", in: style) else { return false }
        return value == "italic" || value == "oblique"
    }

    func styleIndicatesUnderline(_ style: String) -> Bool {
        guard let value = textDecorationValue(in: style) else { return false }
        return value.contains("underline")
    }

    func styleIndicatesStrikethrough(_ style: String) -> Bool {
        guard let value = textDecorationValue(in: style) else { return false }
        return value.contains("line-through")
    }

    /// True when `background-color` (or shorthand `background`) is set to any
    /// visible color, matching editors that emit highlights through inline CSS.
    func styleIndicatesHighlight(_ style: String) -> Bool {
        let value = inlineStyleValue("background-color", in: style)
            ?? inlineStyleValue("background", in: style)
        guard let raw = value, !raw.isEmpty else { return false }
        let nonVisible: Set<String> = [
            "transparent", "none", "inherit", "initial", "unset",
            "currentcolor", "white", "#fff", "#ffffff",
            "rgb(255,255,255)", "rgb(255, 255, 255)"
        ]
        return !nonVisible.contains(raw)
    }

    /// Returns the text-decoration declaration unless it explicitly resolves to
    /// "none" so `text-decoration:none` produces no decoration.
    func textDecorationValue(in style: String) -> String? {
        guard let value = inlineStyleValue("text-decoration", in: style)
            ?? inlineStyleValue("text-decoration-line", in: style),
              !value.contains("none") else {
            return nil
        }
        return value
    }

    /// Pulls a single inline-style declaration value:
    /// `inlineStyleValue("font-weight", in: "color:red; font-weight:bold;")`
    /// returns `"bold"`.
    func inlineStyleValue(_ property: String, in style: String) -> String? {
        for declaration in style.split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            if key == property {
                return parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}
