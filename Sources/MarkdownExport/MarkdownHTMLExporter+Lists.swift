import Foundation
import MarkdownCore
import MarkdownRender

extension MarkdownHTMLExporter {
    /// One list item flattened for nesting: its indent depth, its marker family,
    /// and its already-rendered inline HTML (without the surrounding `<li>`).
    struct ListEntry {
        let depth: Int
        let marker: ListMarker
        /// The item's rendered inline HTML (without the surrounding `<li>`). A
        /// lazy/indented paragraph continuation with no blank line before it is
        /// appended here with a soft break, keeping the item a single paragraph.
        var contentHTML: String
        /// The item's own number for ordered items, used to set `<ol start>` when
        /// a list begins at something other than 1. `nil` for non-ordered items.
        var orderedStart: Int?
        /// Whether a list that this item opens at the top level starts at the right edge.
        var startsAtRight = false
        /// Already-rendered HTML for continuations that appear in source BEFORE
        /// the item's first sublist child — paragraph continuations pre-wrapped
        /// as `<p>…</p>`, plus indented fenced code, blockquotes, headings,
        /// thematic breaks, math, alerts, and pipe tables. Non-empty implies
        /// the list element is loose.
        var bodyContinuations: [String] = []
        /// Continuations that appear in source AFTER the item's sublist
        /// children, emitted just before the item's `</li>` so the sublist
        /// sits between pre and post continuations.
        var postChildrenContinuations: [String] = []
        /// Whether a blank line separated this item from the preceding block in the
        /// run. A blank between two siblings of the same list element makes that
        /// element loose (CommonMark); a blank before a list's first item does not.
        var precededByBlank: Bool = false
        /// The column where this item's content starts — leading indent + marker
        /// width. Used to attach an absorbed block (paragraph, code, quote, …)
        /// to the deepest entry whose content column matches the block's leading
        /// indent, so `- a\n  - nested\n  > outer` attaches the quote to `a`,
        /// not the nested item.
        var contentIndent: Int = 0
    }

    enum ListMarker: Equatable {
        /// Unordered items track their bullet character so a `-`/`*`/`+`
        /// transition closes the `<ul>` and opens a new one, per CommonMark.
        case unordered(marker: Character)
        /// Ordered items track the marker separator (`.` vs `)`) so a `1.`/`1)`
        /// transition closes the `<ol>` and opens a new one, per CommonMark.
        case ordered(separator: Character, checked: Bool? = nil)
        case task(checked: Bool)

        var taskCompletion: Bool? {
            switch self {
            case .ordered(_, let checked): return checked
            case .task(let checked): return checked
            case .unordered: return nil
            }
        }

        var openTag: String {
            switch self {
            case .ordered: return "<ol>"
            case .task: return "<ul class=\"task-list\">"
            case .unordered: return "<ul>"
            }
        }

        var closeTag: String {
            if case .ordered = self { return "</ol>" }
            return "</ul>"
        }

        /// Two markers open the same list element: ordered items share an `<ol>`
        /// only if they use the same separator (`.` vs `)`), unordered items
        /// share a `<ul>` only if they use the same bullet character, and task
        /// items share with each other and with unordered items so a list
        /// mixing tasks and plain bullets stays one `<ul>`.
        func sharesListElement(with other: ListMarker) -> Bool {
            switch (self, other) {
            case (.ordered(let lhs, _), .ordered(let rhs, _)): return lhs == rhs
            case (.ordered, _), (_, .ordered): return false
            case (.unordered(let lhs), .unordered(let rhs)): return lhs == rhs
            default: return true
            }
        }
    }

    /// Builds nested `<ul>`/`<ol>` HTML from a flat run of list entries ordered
    /// as they appear in the source. A deeper entry opens a sublist inside the
    /// current (still-open) `<li>`; a shallower entry closes sublists back to its
    /// depth; a same-depth entry of a different family closes and reopens the
    /// list element. A depth jump greater than one nests a single level (HTML has
    /// no notion of skipped levels).
    ///
    /// Loose-ness follows CommonMark and is decided per list element, not per run:
    /// a list element is loose when any of its direct child items is separated from
    /// a previous sibling by a blank line, or carries a continuation paragraph.
    /// Loose items wrap their inline text in `<p>` (and each continuation paragraph
    /// in its own `<p>`); a tight list emits bare `<li>` text. An outer list can be
    /// loose while a nested sublist stays tight, and vice versa.
    static func renderNestedList(_ entries: [ListEntry]) -> String {
        var html = ""
        var stack: [ListMarker] = []
        var depths: [Int] = []
        var looseStack: [Bool] = []
        // The entry index that owns each currently-open `<li>`. Used to emit
        // post-children continuations just before that `</li>` closes.
        var ownerStack: [Int] = []
        func closeCurrentLI() {
            if let owner = ownerStack.popLast() {
                html += entries[owner].postChildrenContinuations.joined()
            }
            html += "</li>"
        }

        func itemBody(_ entry: ListEntry, loose: Bool) -> String {
            let inline: String
            if let checked = entry.marker.taskCompletion {
                let box = checked ? "<input type=\"checkbox\" disabled checked>" : "<input type=\"checkbox\" disabled>"
                inline = "\(box) \(entry.contentHTML)"
            } else {
                inline = entry.contentHTML
            }
            if !loose && entry.bodyContinuations.isEmpty { return inline }
            // Loose items wrap inline content in `<p>`; continuations
            // (paragraphs, fenced code, blockquotes) follow in source order.
            return (["<p>\(inline)</p>"] + entry.bodyContinuations).joined()
        }

        // The opening tag, carrying `start` when an ordered list begins past 1.
        func openTag(_ entry: ListEntry) -> String {
            var tag = entry.marker.openTag
            if case .ordered = entry.marker, let start = entry.orderedStart, start != 1 {
                tag = "<ol start=\"\(start)\">"
            }
            return stack.isEmpty && entry.startsAtRight ? "\(tag.prefix(3)) dir=\"rtl\"\(tag.dropFirst(3))" : tag
        }

        // Whether the list element opened at `entries[i]` is loose: scan its direct
        // children (entries at the same depth and family, before depth drops below
        // it or the family changes) for an internal blank or a continuation.
        func elementIsLoose(openingAt i: Int) -> Bool {
            let depth = entries[i].depth, marker = entries[i].marker
            var j = i, seenFirst = false
            while j < entries.count, entries[j].depth >= depth {
                if entries[j].depth == depth {
                    if !marker.sharesListElement(with: entries[j].marker) { break }
                    if !entries[j].bodyContinuations.isEmpty { return true }
                    if !entries[j].postChildrenContinuations.isEmpty { return true }
                    if seenFirst, entries[j].precededByBlank { return true }
                    // A blank line between this item's own content and its first
                    // nested sublist makes the *containing* list loose: the item
                    // directly contains two block-level children (its paragraph
                    // and the sublist) separated by a blank. That blank is
                    // recorded on the sublist's first item — the next, deeper
                    // entry — so the same-depth scan above misses it.
                    if j + 1 < entries.count, entries[j + 1].depth > depth, entries[j + 1].precededByBlank {
                        return true
                    }
                    seenFirst = true
                }
                j += 1
            }
            return false
        }

        for i in entries.indices {
            let entry = entries[i]
            while let topDepth = depths.last, topDepth > entry.depth {
                closeCurrentLI()
                html += stack.removeLast().closeTag
                depths.removeLast()
                looseStack.removeLast()
            }
            if let topDepth = depths.last, topDepth == entry.depth {
                closeCurrentLI()
                if !stack[stack.count - 1].sharesListElement(with: entry.marker) {
                    html += stack.removeLast().closeTag
                    depths.removeLast()
                    looseStack.removeLast()
                    html += openTag(entry)
                    stack.append(entry.marker)
                    depths.append(entry.depth)
                    looseStack.append(elementIsLoose(openingAt: i))
                }
            } else {
                html += openTag(entry)
                stack.append(entry.marker)
                depths.append(entry.depth)
                looseStack.append(elementIsLoose(openingAt: i))
            }
            html += "<li>" + itemBody(entry, loose: looseStack.last ?? false)
            ownerStack.append(i)
        }
        while let marker = stack.last {
            closeCurrentLI()
            html += marker.closeTag
            stack.removeLast()
        }
        return html
    }
}
