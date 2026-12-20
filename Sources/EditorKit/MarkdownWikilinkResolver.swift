import Foundation
import MarkdownCore

/// Resolves the file a `[[wikilink]]` at a click location points to, relative
/// to the current document's folder.
///
/// `[[Page]]` → `Page.md`, `[[Page|Label]]` → `Page.md` (the target is the part
/// before `|`), `[[notes/Page]]` → `notes/Page.md`. An explicit extension is
/// kept as-is (`[[image.png]]` → `image.png`). Resolution is relative to the
/// document's directory; an absolute or parent-escaping target, or a click
/// outside any wikilink, yields `nil`. Pure logic over the parsed spans, so it
/// is unit-testable without the editor.
public enum MarkdownWikilinkResolver {
    public static func target(in source: String, characterLocation: Int, documentURL: URL?) -> URL? {
        guard characterLocation >= 0, let documentURL else { return nil }
        return target(
            in: MarkdownParser().parse(source),
            characterLocation: characterLocation,
            documentURL: documentURL
        )
    }

    public static func target(in document: ParsedMarkdown, characterLocation: Int, documentURL: URL?) -> URL? {
        guard characterLocation >= 0, let documentURL else { return nil }
        if let name = wikilinkName(in: document.spans, characterLocation: characterLocation) {
            return fileURL(forWikilinkName: name, relativeTo: documentURL)
        }
        // A wikilink nested inside emphasis (`**[[Page]]**`) is dropped from the
        // deduped span list by containment but still styled by the renderer's
        // undeduped nested pass — resolve activation from those nested spans so
        // it stays clickable.
        let nested = MarkdownParser().nestedLinkSpans(document.source, blocks: document.blocks)
        guard let name = wikilinkName(in: nested, characterLocation: characterLocation) else { return nil }
        return fileURL(forWikilinkName: name, relativeTo: documentURL)
    }

    private static func wikilinkName(in spans: [MarkdownSpan], characterLocation: Int) -> String? {
        for span in spans {
            guard case let .wikilink(target, _) = span.kind,
                  NSLocationInRange(characterLocation, span.sourceRange) else { continue }
            return target
        }
        return nil
    }

    /// The target file URL for a raw wikilink name (the text inside `[[ ]]`),
    /// or `nil` when the name is empty or escapes the document's directory.
    public static func fileURL(forWikilinkName rawName: String, relativeTo documentURL: URL) -> URL? {
        // Drop a `|Label` alias, then a `#section` heading anchor — both name
        // the same target file (`[[Page#Heading]]` and `[[Page|Label]]` link to
        // Page.md). Scrolling to the section is a future enhancement.
        let beforeAlias = rawName.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).first
            .map(String.init) ?? rawName
        let target = beforeAlias.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first
            .map(String.init) ?? beforeAlias
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/") else { return nil }
        let withExtension = (trimmed as NSString).pathExtension.isEmpty ? "\(trimmed).md" : trimmed
        let base = documentURL.deletingLastPathComponent()
        let resolved = URL(fileURLWithPath: withExtension, relativeTo: base).standardizedFileURL
        // Reject targets that escape the document's directory. Compare on path
        // *component* boundaries: a bare `hasPrefix` would also accept a sibling
        // folder sharing the name prefix (base `…/notes` ⊅ `…/notesX/secret`).
        guard MarkdownWikilinkResolver.path(resolved.path, isWithin: base.standardizedFileURL.path) else { return nil }
        return resolved
    }

    /// True when `path` is `base` itself or a descendant of it, matching on path
    /// separators so `…/notes` does not contain `…/notesX`.
    public static func path(_ path: String, isWithin base: String) -> Bool {
        path == base || path.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }
}
