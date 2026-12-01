# App Store Metadata

This is the working App Store Connect metadata draft for Hi Markdown. Keep it accurate to the shipped product before submission.

## App Name

Hi Markdown

## Subtitle

Write and edit Markdown

## Promotional Text

Edit Markdown as it renders. Click to edit table cells, jump to a heading, or
switch to source whenever you want to see the syntax.

## Description

Hi Markdown is a native Markdown editor for Mac. Open a .md file and edit its
rendered headings, lists, and tables directly. Switch to source view at any time
to work with the underlying Markdown.

- Write in a rendered editor or a syntax-highlighted source view with line numbers.
- Click a table cell to edit it in place. Use Tab to move through the grid.
- Navigate long documents with an outline, search, and a clickable table of contents.
- Render math and Mermaid diagrams on your Mac.
- Work with existing Markdown files and folders. Keep your files in Markdown and
  export to PDF, HTML, or Word when you need another format.

Hi Markdown needs no account and includes no advertising or analytics. The editor
runs locally. Opening links or loading linked images can contact their hosts.

## Keywords

markdown,md,editor,writing,notes,plain text,wysiwyg,tables,mermaid,latex,outline

## Category

Productivity

## Privacy

Hi Markdown does not track users and does not require an account.

The app works with local, user-selected files. It uses the macOS sandbox and security-scoped bookmarks so it can reopen files that the user has explicitly granted access to. Preferences and recent document references may be stored locally with UserDefaults. File timestamps may be read for document safety and conflict detection.

The app does not collect personal data, does not send document contents to a server, and does not include third-party analytics in the current packaging metadata.

Diagnostics are local only. Hi Markdown uses Apple unified logging for coarse lifecycle events such as launch, external document open, and termination decisions. It does not log document contents, does not log file paths, and does not send diagnostics over the network. These logs are intended for local troubleshooting and crash investigation through Apple's system logging tools, not for remote analytics.

## Review Notes

Hi Markdown is a sandboxed macOS Markdown editor.

Reviewers can use the editor as soon as it launches. To exercise the native Mac
workflow, open a Markdown file or paste the [Tidepool Notebook sample](../Samples/tidepool-notebook.md)
into a new document. Change a cell in the rendered table, use Tab to move to the
next cell, and switch to Source Code Mode with the toolbar. Save to a folder
you choose, then reopen the file. The Help menu links to the privacy policy.
The embedded Quick Look extensions preview Markdown files in Finder.

Attach a short recording made using the native Mac candidate to the version’s
**App Review Information** section. Use sample documents and capture the app
window to keep private desktop and document content out of the recording. Check
that App Store Connect has finished processing the attachment before submitting.

## Support URL

https://boyugou.github.io/HiMarkdown/support.html

## Marketing URL

https://boyugou.github.io/HiMarkdown/

## Privacy Policy URL

https://boyugou.github.io/HiMarkdown/privacy.html

## Screenshot Plan

Capture the rendered editor, source mode, and a different document showing
navigation, math, or a diagram. Use a consistent 16:10 size from [Apple’s Mac
screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/).

Capture requirements:

- Real app UI from a build that has passed the verification gate, never a mockup or design-tool composite.
- A realistic Markdown document with headings, lists, links, quotes, and code blocks; no placeholder or lorem ipsum text, test-only labels, unfinished controls, or debug overlays.
- No private local paths, tokens, email addresses, or unreleased data visible on screen.
- Captured at 2x scale with the current app icon, window chrome, typography, and theme.
- Re-captured whenever the UI, theme, menu behavior, or metadata claims change, so the set always matches the shipped build.

## Submission Checklist

- Confirm the submitted binary is signed with the correct distribution identity.
- Confirm sandbox entitlements match App Store policy.
- Confirm privacy answers match `Packaging/PrivacyInfo.xcprivacy`.
- Confirm app icon assets are present and referenced by the bundle.
- Confirm all support and marketing URLs are live.
- Confirm screenshots match the shipped UI.
- Confirm the app opens, edits, and saves plain Markdown files without requiring network access.
- Confirm no tracking, analytics, account, or server claims are contradicted by the binary.

## iOS / iPadOS App

Working metadata for the iOS/iPadOS app (`Apps/iOS`, bundle id
`com.boyugou.himarkdown`, shared with the native macOS app). Keep it accurate to the shipped build.

### Subtitle

Markdown for iPhone and iPad

### Promotional Text

Open, read, and edit plain Markdown files from the Files app and iCloud
Drive in a native WYSIWYG editor — the same engine as Hi Markdown for Mac.

### Description Points

- Document-browser app over plain `.md` files: open in place from Files,
  iCloud Drive, and other providers; no import step, no private format.
- WYSIWYG editing over the verbatim source: headings, emphasis, lists,
  task checkboxes (tap to toggle), blockquotes, code blocks with syntax
  highlighting, tables rendered as grids with in-place cell editing,
  offline MathJax math, and offline Mermaid diagrams.
- Structured typing: Return continues lists and quotes, ordered lists
  renumber themselves, delimiters pair, and a keyboard toolbar puts
  formatting one tap away. Full hardware-keyboard shortcuts on iPad.
- Find & replace with the system find panel; Handoff between devices;
  two documents side by side in Split View on iPad.
- Share as HTML or PDF, rendered offline with math and diagrams.
- No account, no tracking, no analytics. The privacy manifest declares
  file-timestamp and user-defaults use only.

### Review Notes

Create a document in My Files, open an external Markdown file through Files, or send text to Hi Markdown through the share sheet. Math and diagram rendering runs on the device. Loading a remote image contacts its source. The main app shares its selected accent color with the share extension through the App Group.
