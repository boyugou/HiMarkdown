import AppKit

extension MarkdownTextViewContainer {
    /// Whether Cmd-click at `characterLocation` would activate a link-family
    /// target (link/image destination, wikilink, hashtag, footnote
    /// reference↔definition jump). Hover affordance only: reads the LAST
    /// RENDERED parse — stale by at most one debounce frame — and never
    /// parses, so it is safe to call per mouse move (behind the cursor
    /// affordance cache). Mirrors `openLink(at:)`'s resolver chain without
    /// performing any action.
    func linkActivationAvailable(at characterLocation: Int) -> Bool {
        guard let document = lastRenderedDocument else { return false }
        if MarkdownFootnoteNavigation.counterpartLocation(
            in: document, source: document.source, characterLocation: characterLocation
        ) != nil {
            return true
        }
        if MarkdownLinkActivationResolver.destination(
            in: document, characterLocation: characterLocation, nestedLinks: lastRenderedNestedLinkSpans ?? []
        ) != nil {
            return true
        }
        if canFollowWikilinks, MarkdownWikilink(
            in: document, at: characterLocation, nestedLinks: lastRenderedNestedLinkSpans ?? []
        ) != nil {
            return true
        }
        return MarkdownHashtagResolver.tag(in: document, characterLocation: characterLocation) != nil
    }
}
