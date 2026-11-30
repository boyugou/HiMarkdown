# App Store Metadata

This is the working App Store Connect metadata draft for Hi Markdown. Keep it accurate to the shipped product before submission.

## App Name

Hi Markdown

## Subtitle

Native Markdown editor

## Promotional Text

Write and edit plain Markdown files in a focused, native macOS Markdown editor built for fast reading, direct editing, and careful file handling.

## Description

Hi Markdown is a native macOS Markdown editor for writers, developers, and researchers who want a clean writing surface without giving up control of their files.

The app is designed around plain Markdown files, user-selected file access, and a responsive editor built on Apple-native technologies. It focuses on the core loop that matters most: open a Markdown file, read it comfortably, edit it directly, and save it safely.

Planned submission copy should be reviewed against the exact shipped build before release. Do not claim iCloud sync, collaboration, AI features, or mobile support until those features are implemented, tested, and included in the submitted binary.

Key points for the first public release:

- Native Mac app experience.
- Direct editing of plain Markdown files.
- Sandboxed access to user-selected files.
- No account requirement.
- No tracking.
- No third-party analytics.
- Document safety checks for unsaved changes, recovery drafts, and coordinated saves.

## Keywords

markdown, editor, writing, notes, plain text, developer, documents, mac, native, text

## Category

Productivity

## Privacy

Hi Markdown does not track users and does not require an account.

The app works with local, user-selected files. It uses the macOS sandbox and security-scoped bookmarks so it can reopen files that the user has explicitly granted access to. Preferences and recent document references may be stored locally with UserDefaults. File timestamps may be read for document safety and conflict detection.

The app does not collect personal data, does not send document contents to a server, and does not include third-party analytics in the current packaging metadata.

Diagnostics are local only. Hi Markdown uses Apple unified logging for coarse lifecycle events such as launch, external document open, and termination decisions. It does not log document contents, does not log file paths, and does not send diagnostics over the network. These logs are intended for local troubleshooting and crash investigation through Apple's system logging tools, not for remote analytics.

## Review Notes

Hi Markdown is a sandboxed macOS Markdown editor.

The submitted build should include:

- `Contents/Info.plist` with Markdown document type declarations.
- `Contents/Resources/HiMarkdown.entitlements` with app sandbox, user-selected read-write access, and app-scoped bookmarks.
- `Contents/Resources/PrivacyInfo.xcprivacy` declaring no tracking and no collected data.

Reviewer workflow:

1. Launch Hi Markdown.
2. Open or create a `.md` file from a user-selected location.
3. Edit Markdown content in the main editor.
4. Save the file.
5. Quit and reopen the app to confirm the document opens through the granted file access path.

Reviewers can use the editor without signing in.

## Support URL

https://boyugou.github.io/HiMarkdown/support.html

## Marketing URL

https://boyugou.github.io/HiMarkdown/

## Privacy Policy URL

https://boyugou.github.io/HiMarkdown/privacy.html

## Screenshot Plan

Required screenshot set before submission:

- Main editor with a realistic Markdown document.
- Inline editing and rendered Markdown styling in the same document.
- Open document workflow for a user-selected Markdown file.
- Unsaved changes or recovery-safe document state.
- Settings window showing focused, native macOS controls.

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
