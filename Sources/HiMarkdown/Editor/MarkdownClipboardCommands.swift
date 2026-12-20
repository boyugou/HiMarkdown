import AppKit
import Foundation
import UniformTypeIdentifiers

/// Clipboard utilities for the "Copy as Plain Text" and "Paste as Plain Text"
/// editor commands. The functions here are pure helpers that operate on
/// strings or the system pasteboard so they can be exercised in isolation
/// from the editor view.
enum MarkdownClipboardCommands {
    static func plainText(
        from text: String,
        ranges: [NSRange]? = nil,
        options: MarkdownSyntaxOptions = .default
    ) -> String {
        plainContent(from: text, ranges: ranges, options: options).text
    }

    static func plainContent(
        from text: String,
        ranges: [NSRange]?,
        options: MarkdownSyntaxOptions
    ) -> (text: String, isTabular: Bool) {
        let document = MarkdownParser(syntaxOptions: options).parse(text)
        let projection = MarkdownClipboardProjection(document: document, options: options)
        return projection.clipboardContent(in: ranges ?? [NSRange(location: 0, length: text.utf16.count)])
    }

    /// Reads the system pasteboard and returns the plain-text payload, if any.
    static func currentPasteboardPlainText() -> String? {
        NSPasteboard.general.string(forType: .string) ?? tabularText(from: .general)
    }

    static func tabularText(from pasteboard: NSPasteboard) -> String? {
        for type in [NSPasteboard.PasteboardType.tabularText, .init(UTType.tabSeparatedText.identifier)] {
            if let value = pasteboard.string(forType: type) { return value }
        }
        return nil
    }

    /// Replaces the system pasteboard contents with `text` as plain text.
    static func writePlainText(_ text: String, isTabular: Bool = false) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        if isTabular { pasteboard.setString(text, forType: .tabularText) }
    }

    /// Replaces the system pasteboard contents with rendered HTML plus a
    /// plain-text fallback for targets that cannot consume HTML.
    static func writeHTML(_ html: String, plainText: String, isTabular: Bool = false) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(html, forType: .html)
        pasteboard.setString(plainText, forType: .string)
        if isTabular { pasteboard.setString(plainText, forType: .tabularText) }
    }
}
