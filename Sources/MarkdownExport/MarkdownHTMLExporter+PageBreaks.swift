import Foundation

/// The page breaks that a `style` attribute asks for, as an attribute of its own,
/// or nil when it asks for none. A page break is the only thing a document may
/// say with `style`: other declarations can cover the page or fetch an address.
/// The result is made of constants, so nothing of the author's text is in it.
func pageBreakAttribute(fromStyle value: String) -> String? {
    let text = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    var edges: Set<String> = []
    for declaration in text.lowercased().split(separator: ";") {
        let parts = declaration.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let request = parts[1].split(separator: "!").first,
              ["always", "page", "left", "right"].contains(request.trimmingCharacters(in: .whitespaces))
        else { continue }
        switch parts[0] {
        case "page-break-before", "break-before": edges.insert("before")
        case "page-break-after", "break-after": edges.insert("after")
        default: continue
        }
    }
    guard !edges.isEmpty else { return nil }
    return " style=\"" + edges.sorted().map { "page-break-\($0): always;" }.joined(separator: " ") + "\""
}

/// Matches a `style` attribute that `pageBreakAttribute` did not write.
let foreignStyleAttributePattern =
    "style(?!=\"page-break-(?:before|after): always;(?: page-break-before: always;)?\")"
