# iOS/iPadOS "My Files"

How Hi Markdown stores and surfaces documents on iOS/iPadOS: an app-owned local
store presented through a native sidebar browser, and files and folders from the
rest of the Files app (iCloud Drive, third-party providers) that are edited where
they are.

## Design stance: a native sidebar browser over OS-managed storage

`MyFilesViewController` is the app's own document browser: a macOS-style
sidebar list (icon, name, date; folders first) over the app's on-device
Documents folder, with the currently open document marked the way a mature
sidebar marks its selection. It is not a reimplementation of the Files app —
folder creation, rename, move, trash, sharing, and the Inbox drop target are
all handled by the OS primitives the local store is built on.

Deliberately out of scope: a custom Dropbox / Google Drive integration. Those
mount as Files providers and are reachable through the system Files app
already.

The list follows its folder. A file added, renamed, or removed by another app
appears while the list is on screen, so there is no manual refresh.

The list shows every file type the app opens (`MarkdownFileTypes`). A name keeps its
extension unless it is `.md`. A cloud symbol marks a document that a sync service
has not downloaded yet; opening it downloads it.

One button starts a new note: beside the search field on an iPhone, at the top of the
sidebar on an iPad. Everything else is in the menu at the top. **Select** shows a check
circle in each row, with Move and Delete at the bottom.

## The name of a note

A new note is called "Untitled" until its first line has words. Then the file takes that
line as its name, without Markdown and with at most 60 characters, and follows it two
seconds after the last change and when the note closes. A number is added when the name
is taken. The file stops following the line when the person renames it or closes it. A
note that is left without a word is removed.

Tapping the title above a document renames any document except a single outside file,
because the app has no permission for the folder around it. `MarkdownUIDocument.move`
moves the open file through file coordination, so typing continues while it happens.

## Links to what is renamed or moved

After a rename or a move in the app, `LinksToMovedNotes` reads the notes of the same
folder, which is My Files or an added one, and finds those whose links lead to the old
place. The rules for links are those of the [Mac](spec/files-workspace-appearance.md):
`MarkdownMovedLinks` in `EditorKit` serves both. `MovedNotes` asks once whether to update
them. **Settings → When a linked file is renamed or moved** answers for good.

The changes are written through file coordination, away from the main thread, and each
file is read again just before. An open note saves its text first and takes the change
in like one from another app. `FileMoves` lets all windows rename, move and write links one
after another, because the notes are found by their places. A question holds nothing up:
when something else moves meanwhile, a new one comes for all of it.

Notes that are only in iCloud are left out, because reading them would download them. A
note that is itself moved gets five seconds to arrive, since its own relative links need a
change. The app names those that did not come in time.

## Files and folders outside the app

A document opened from the Files app, or through **… › Open from Files…**, is edited
where it is, and **… › Add Folder…** does the same for a whole folder. The root
list shows them under **Other Locations**, above the app's own folder: folders until
they are removed from the list, and the ten files opened last. Removing one from the
list never touches the file.

`OutsideLocations` keeps a bookmark for each of them, which finds a file again after
it was moved or renamed. Opening a folder, resolving a bookmark, and moving files
happen away from the main thread, because a sync service can keep them waiting. A
copy that another app hands over (`openInPlace` is false) joins My Files.

Permission for a single file does not include the folder around it, where its
pictures are. The editor offers to choose that folder once when a picture cannot be
read, and asks for it when one is added.

`MarkdownUIDocument` reads and writes through file coordination, so an open document
follows a move or rename made elsewhere. A document that is deleted elsewhere closes
and stays deleted, unless it has text that was never saved. The bookmark of a file or
folder follows it into the trash; there it counts as missing, because what is written
there is lost when the trash is emptied.

### Saving, and changes made elsewhere

The editor writes two seconds after the last keystroke, and every ten seconds while
someone keeps typing. `UIDocument` alone would wait fifteen seconds and would not write
while typing goes on.

Another device, another app, or another window can write into the file at any time, and
not every change is announced: none is while the app is in the background. So the
document keeps the bytes that it last read or wrote, and compares them with the file
when the system reports a change, when the app comes back, and before each time it
writes. It never writes over bytes that it has not seen.

What was written elsewhere is brought into the text at once. Unsaved text stays:
`TextMerge` brings both changes together when they touch different lines. Only when
both changed the same lines does the editor ask, and nothing is written until the
answer. If nobody can be asked, because the document closes or the app goes to the
background, both versions are kept.

### Two versions of one document

A sync service that finds two versions keeps both, and the editor asks the same
question: keep both, this one, or the other one. **Keep Both** writes the other version
beside the document, named after the device it comes from. A version is discarded only
after the text that stays is in the file, and only if the question was about it. While
one version cannot be read, there is no question.

## Deleting

Deleting moves an item to the system's trash (`FileManager.trashItem`), and a message
offers to undo it. The Files app shows it under **Recently Deleted**. A service without
a trash gets a question first, because the deletion is final there.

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

`[[Page]]` opens the note of that name wherever it is in My Files, and makes it if
nobody has written it yet.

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
├── iCloud Drive                ← files and folders edited in place
└── <third-party providers>     ← files and folders edited in place
```

### Local store

`UIFileSharingEnabled` (+ `LSSupportsOpeningDocumentsInPlace`) exposes the app's
`Documents/` directory as **On My iPhone/iPad › Hi Markdown**. This is the
on-device, non-synced store, and it is what `MyFilesViewController` lists. The
OS provides folder creation, rename, move, trash, and the `Documents/Inbox`
drop target for "Open in Hi Markdown" from other apps — no app code required
beyond the Info.plist keys.

### iCloud store

There is no iCloud folder of the app's own. Adding any folder of iCloud Drive to the
list has the same effect and leaves the choice of the folder to the person.

## Why this satisfies "My Files"

- **An app-owned folder** — the local store lives under "Hi Markdown" in the
  Files app and accepts arbitrary sub-folders created there.
- **A native browser** — `MyFilesViewController` lists that folder directly,
  rather than delegating to system document-browser chrome.
- **Files integration** — files and folders of iCloud Drive and third-party
  providers appear in the same list and are edited in place.
- **Inbox** — `Documents/Inbox` receives files shared into the app.
