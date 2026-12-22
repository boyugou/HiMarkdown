# iOS/iPadOS "My Files"

How Hi Markdown stores and surfaces documents on iOS/iPadOS: an app-owned local
store presented through a native sidebar browser, with full read/write access
to the rest of the Files app (iCloud Drive, third-party providers) for
everything outside that local store.

## Design stance: a native sidebar browser over OS-managed storage

`MyFilesViewController` is the app's own document browser: a macOS-style
sidebar list (icon, name, date; folders first) over the app's on-device
Documents folder, with the currently open document marked the way a mature
sidebar marks its selection. It is not a reimplementation of the Files app —
folder creation, rename, move, trash, sharing, and the Inbox drop target are
all handled by the OS primitives the local store is built on. Files elsewhere
(iCloud Drive, third-party providers) remain reachable by opening them
in-place through the system Files app, which honors `LSSupportsOpeningDocumentsInPlace`.

Deliberately out of scope: a custom Dropbox / Google Drive integration. Those
mount as Files providers and are reachable through the system Files app
already.

The list follows its folder. A file added, renamed, or removed by another app
appears while the list is on screen, so there is no manual refresh.

## Searching a folder

Search includes the current folder and its descendants. File and folder names
appear first, followed by Markdown documents whose text contains the query.
Matching ignores case and accents. Body results show a short excerpt around
the first match. Tapping one takes you to that passage and briefly highlights
the words. The editor keeps its selection, and the query stays in My Files
when you return. If the document has changed, the editor looks for the words
again in its current text. Closing or switching documents refreshes the
results to reflect the saved edits.

The browser searches up to 8,000 entries and returns up to 100 results. It
reads the bodies of Markdown files up to 2,000,000 bytes, including UTF-8 files
and UTF-16 or UTF-32 files with a byte-order mark. Larger files are searchable
by name.

## Links and sharing

A relative link from one note to another opens that note in the editor, at the
linked heading when the address has one. A link to a file outside the app's
folder or to a website opens through the system.

Sharing a document that uses local pictures shares them with it. Pictures beside
the document go as separate files. When pictures are in other folders, the
document and its pictures go as one zip archive that keeps the folders, so the
links still work when it is opened.

## The storage locations

```
Files app
├── On My iPhone/iPad
│   └── Hi Markdown/            ← LOCAL store (on-device, not synced;
│       └── Inbox/                listed by MyFilesViewController)
├── iCloud Drive                ← reachable, open-in-place (not app-owned yet)
└── <third-party providers>     ← reachable, open-in-place
```

### Local store

`UIFileSharingEnabled` (+ `LSSupportsOpeningDocumentsInPlace`) exposes the app's
`Documents/` directory as **On My iPhone/iPad › Hi Markdown**. This is the
on-device, non-synced store, and it is what `MyFilesViewController` lists. The
OS provides folder creation, rename, move, trash, and the `Documents/Inbox`
drop target for "Open in Hi Markdown" from other apps — no app code required
beyond the Info.plist keys.

### iCloud store

An iCloud-synced **Hi Markdown** folder (visible in Files on every signed-in
device) is not yet available; today's remote-sync path is opening files
in-place from iCloud Drive through the system Files app, the same as any other
third-party provider.

## Why this satisfies "My Files"

- **An app-owned folder** — the local store lives under "Hi Markdown" in the
  Files app and accepts arbitrary sub-folders created there.
- **A native browser** — `MyFilesViewController` lists that folder directly,
  rather than delegating to system document-browser chrome.
- **Files integration** — iCloud Drive and third-party providers remain one
  system-Files-app hop away, opened in-place.
- **Inbox** — `Documents/Inbox` receives files shared into the app.
