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
