# Images and Raw HTML

This specification covers how Hi Markdown handles image references and embedded
raw HTML: the image syntax it parses, how local and remote image paths resolve,
the image-management and upload workflows it provides, and the rules governing
which HTML tags render, which pass through verbatim on export, and which stay
escaped for safety. Each feature carries a status of **Supported**, **Partial**,
or **Planned**. Throughout, Hi Markdown preserves the underlying `.md` source
byte-for-byte: rendering changes only how source is displayed, never the
characters on disk.

## Images

### Image reference syntax

**Status:** Supported

Images are written as references, since Markdown is plain text and cannot embed
image data. The syntax is `![alt](src "title")`, where `alt` is the alternative
text, `src` is a remote URL (for example `https://example.com/image.png`) or a
file path (for example `../images/test.png`), and the optional `"title"` is a
tooltip. The reference form `![alt][id]` with a matching `[id]: src "title"`
definition is also supported. The editor shows an inline preview of the resolved
image while keeping the Markdown source intact.

### Relative and absolute path resolution

**Status:** Supported

A relative `src` resolves against the location of the current `.md` file. For a
document saved at `/<dir>/test.md`, `![img](image.png)` resolves to
`/<dir>/image.png`, and `![img](sub/image.png)` resolves to `/<dir>/sub/image.png`.
An absolute filesystem path or a remote URL is used as written.

On Mac, when Hi Markdown lacks access to an image, **Open Folder…** starts
in the image’s folder. Granting access refreshes the open document. Hi Markdown
remembers authorized folders when the document is opened again, including
from Finder. Exports use those same folder permissions.

### Remote image loading

**Status:** Supported

An `http`/`https` image is fetched and rendered inline. The fetch is
asynchronous and cached: the first render shows a panel with the description of
the image, and the image appears once the bytes arrive, so a render pass never
blocks on the network. An address that gave no image is asked again after a
minute. Loading is on by default and gated by the **Load remote images**
preference (General > Images); with it off, no network request is made (local-file and `data:` images are
unaffected either way). The fetch is deliberately narrow: only `http`/`https`
URLs, an ephemeral session with no cookies or stored credentials, redirects
refused if they leave `http`/`https`, a response-size cap and request timeout,
and the payload must decode as a real image. The sandbox and Developer ID
builds carry only the outbound-only `com.apple.security.network.client`
entitlement (no server entitlement).

### Images that cannot be shown

**Status:** Supported

An image on a line of its own that cannot be shown becomes a panel as wide as
the text. It has the description of the image, or the name of its file, and the
reason: the file was not found (with its path), it is not a picture, its folder
needs access, the document is not saved and the path is relative, there is no
address, the host did not answer with a picture, or remote images are turned
off. While an image is on its way, the panel gives no reason and has the same
height. An image in a sentence becomes a label with its description. VoiceOver
reads both.

The caret shows the source, as for every image in a sentence. On the Mac, a
click on the panel puts the caret at the end of the address. Exports are not
affected: they keep the reference.

### Badge / linked-image rendering

**Status:** Supported

An image that is the entire clickable content of a link — the badge pattern
`[![alt](img)](href)` — renders as the image (local or remote per the rules
above) rather than as the literal `![alt](img)` text, with both the image's own
markup and the wrapping `[` / `](href)` concealed. Activating the badge opens
the wrapping link's `href`. With the caret inside, the link reveals its source
for editing, matching how a bare inline image reveals on focus.

### Image root URL front matter

**Status:** Partial

For website-building workflows, a per-document YAML/TOML front-matter key
`root-url` defines a directory that absolute-rooted image paths resolve against,
so a path such as `![alt](/blog/img/test.png)` resolves below the configured
root rather than against the filesystem root. The root is applied consistently
to every absolute-rooted image in the document (in-editor preview and the image
context-menu actions), for both an absolute `root-url` and one relative to the
document's own directory. The root only redirects local-file resolution; the
written `.md` path is never rewritten, and `http(s)` and `data:` images are
unaffected.

Still planned: a "Use Image Root Path" command (Format > Image) that fills in
the `root-url` key automatically — for now it is written by hand.

### Insertion methods

**Status:** Supported

Beyond typing the Markdown directly, images can be inserted through several
paths: an "Image" menu command that pre-fills `src` from a clipboard image URL
when one is present; drag and drop of one or more image files into the document;
selecting local files through a file browser; and pasting image data from the
clipboard on Mac, iPhone, and iPad. Pasted raster data is preserved when its
format can be embedded. Other supported rasters such as TIFF are converted to
PNG. Clipboard images become ordinary Markdown references. A pasted picture
can be embedded directly when there is no document URL or the adjacent folder
cannot be written. Finder image file pastes into saved Mac documents follow the
same copy settings as drag and drop.

### Copy images to a destination folder

**Status:** Partial

Inserted local images (dragged, pasted as files, or pasted as raw image data)
are handled per the **image insert behavior** preference
(`EditorPreferences.imageInsertBehavior`, surfaced in General > Images):

- **Copy to the assets folder** (default) — copy into a sibling folder (name
  configurable, default `assets/`) and rewrite the reference to the relative
  path (`MarkdownImageImporter`).
- **Copy next to the document** — copy into the document's own folder.
- **Reference the file in place** — insert a reference without copying.
- **Embed inline as base64** — embed the bytes as a `data:` URL for a
  self-contained document (raster types only — png/jpeg/gif/webp/bmp; other
  types fall back to copying since other `data:` image payloads are stripped by
  export sanitization).

### Generated path syntax

**Status:** Planned

Preferences control the form of generated image paths: prefer a relative path
when the image lies within the document's directory tree; ensure a leading `./`
on relative paths for tools that require it; and auto-escape image URLs on insert,
converting a readable unescaped path with spaces or non-ASCII characters into its
percent-encoded form. Unescaped paths such as `![image](./Name 名字.png)` remain
valid and readable when auto-escaping is off.

### Image management commands

**Status:** Planned

Context-menu and Format > Image commands manage inserted images: Delete Image
removes both the Markdown reference and the file on disk; Move Image relocates the
file (optionally renaming it) and updates the reference; Copy Image duplicates the
file while keeping the original and updates the reference; and Move All Images /
Copy All Images relocate or duplicate every image in the document. Move All and
Copy All also download remote images into the target folder and convert their
references to local paths. When a document is renamed or moved, Hi Markdown offers
to relocate its associated image folder.

### Image upload services

**Status:** Planned

Inserted images can be uploaded to an external image host instead of being stored
locally, with the reference rewritten to the returned URL. The uploader is
configurable, supporting external upload programs and custom commands. Upload
configuration accepts the `${filename}` and `${filepath}` variables for
constructing per-image commands.

### Image tag attributes and alignment

**Status:** Partial

A paragraph whose only content is a single image is center-aligned by default
through the export stylesheet, and this default is overridable with custom CSS.
Markdown provides no native alignment markup; alignment is expressed with HTML
when needed. A lone `<img src="…">` raw-HTML block renders in the editor as the
image it references (resolved by the same path as Markdown images), honoring the
tag's `width` / `height` attributes; the raw tag returns for editing when the
caret enters the block. The same `width`/`height` sizing now also applies to a
local-file Markdown image carrying a `=WxH` size hint. Positioning through the
`align` attribute and CSS `float`, and `<img>` inside the inline flow, remain
Planned.

### Editor magnification (zoom)

**Status:** Supported

The editor view is magnified by changing the body font size: through the View
menu and keyboard shortcuts (Zoom In / Out / Actual Size), through a two-finger
trackpad pinch, and through Command + scroll-wheel (scroll up to zoom in). All
routes share one clamped font-size preference, so the zoom level persists and is
consistent across gestures. Zooming the source text rather than scaling a
rendered bitmap keeps glyphs crisp at every level. Separately, double-clicking a
rendered image opens it at full resolution in a full-window overlay (a lightbox),
dismissed by a click anywhere or the Escape key.

### Auto-reload of failed images

**Status:** Planned

Local images that fail to load are automatically reloaded when the window regains
focus, and a "Reload All Images" command (Format > Image) clears the image cache
and forces a reload of every image in the document.

## Raw HTML

Hi Markdown renders HTML through an allow-list. Tags on the list render in the
editor and are emitted verbatim on HTML export; tags off the list, including any
executable or interactive element, stay escaped and display as ordinary text.
Scripts are never executed: `<script>` tags and event attributes such as `onload`
are not honored, and the `id`, `class`, and `data-*` attributes are dropped when
rendering (they are still preserved in the source and on export of allow-listed
tags). This keeps embedded HTML inert while preserving document content exactly.

### Inline HTML tags

**Status:** Supported

The allow-listed paired inline tags `<kbd>`, `<mark>`, `<sub>`, `<sup>`, `<ins>`,
`<samp>`, and `<u>` are styled in the editor and passed through verbatim on HTML
export. `<u>` produces underline, `<mark>` highlight, `<sub>` / `<sup>`
subscript and superscript, and `<kbd>` / `<samp>` monospaced text on the badge
of inline code. The tags can contain Markdown and each other. These render like
native inline Markdown markers such as `**` — the styling appears as the closing
tag is typed.

### HTML entities

**Status:** Supported

Named (`&copy;`, `&reg;`), decimal (`&#182;`, `&#8212;`), and hexadecimal
(`&#x2014;`, `&#x1D517;`) HTML entity references in prose are preserved on HTML
export so the browser renders the character. Inside code spans and code blocks
they remain literal. Entering the Unicode character directly is generally more
readable and portable.

### Raw HTML blocks

**Status:** Supported

A line beginning with an allow-listed block-level tag starts a raw HTML block that
runs to the next blank line. The allow-list covers structural, semantic, and
container elements such as `<details>`, `<div>`, `<table>`, `<section>`,
`<figure>`, and the list and table sub-elements. A blank line inside the block
ends it, so an interior blank line splits one block into two.

A small set of known structural tags renders richly in the editor — their
structural tag lines are concealed and collapsed to leave no blank gap, and their
inner content renders styled:

- `<details>` / `<summary>`: the disclosure tags conceal and the summary text
  renders as a bold disclosure title. Text on the same line as a tag stays visible.
- `<figure>` / `<figcaption>`: the figure tags conceal and the caption text
  renders as a centered, smaller, italic caption in the secondary text color.

Every other allow-listed block tag — `<div>`, `<section>`, table and list
sub-elements, and any container not in the rich set — is shown as de-emphasized
source in the editor. Markdown syntax inside any raw HTML block is not reparsed;
the styled inner text (a bold summary, an italic caption) is rendered by font
alone over the literal characters, so `**bold**` in a summary keeps its literal
asterisks. The styling is editor display only and never alters the bytes on disk.

All raw HTML blocks — rich or shown as source — are emitted verbatim on HTML
export, with their attributes sanitized: event handlers (`on*`) and `style` are
stripped (only a [page break](export.md#pdf-page-breaks) in a `style` is kept), and `href`/`src` values are run through the URL-scheme sanitizer (see
"Escaped executable and interactive tags"). The element structure is preserved,
so a collapsible `<details>` still renders in the browser.

### HTML comments

**Status:** Supported

`<!-- … -->` comments, including multi-line comments, are recognized and rendered
as de-emphasized metadata. They are omitted from exported and printed output.
Text behind `-->` on the same line is ordinary text and is exported.
Toggle Comment (⌘⌥/) wraps a selection in `<!-- … -->` for hiding draft passages.

### Escaped executable and interactive tags

**Status:** Supported

`<script>`, `<style>`, `<iframe>`, `<form>`, and other executable or interactive
elements are not allow-listed. They are not rendered and are shown as escaped,
literal text in both the editor and exported output. The safety boundary has
three parts, all enforced at the export emit site (the export HTML is rendered by
the app's own WebKit and shared as a file): non-allow-listed tags are escaped;
allow-listed raw-HTML tags keep only safe attributes (`on*` stripped, and `style`
reduced to a page break or stripped);
and every `href`/`src` — from Markdown links/images and from raw HTML — is passed
through a URL-scheme sanitizer that blocks `javascript:`, `vbscript:`, and
non-image `data:` URLs (matching browser normalization: entity-decoded,
control/whitespace-stripped, case-insensitive), allowing only `data:image/*`.
Dangerous URLs become `#`. So no embedded markup can run code or apply external
styling.

### Ruby annotations

**Status:** Supported

Ruby annotation markup — `<ruby>` with nested `<rt>`, as in
`<ruby>漢<rt>ㄏㄢˋ</rt></ruby>` — renders the reading (furigana) centered above
its base text in the editor. The base and reading may not contain a nested `<`,
which keeps a malformed or unrelated tag from being absorbed. HTML export emits
the same `<ruby>…<rt>…</rt></ruby>` element; the reading is HTML-escaped. Word
and character counts measure the base text and ignore the reading. Pasting a web
page that contains `<ruby>` preserves the annotation (`<rp>` fallback
parentheses are dropped).

### Embedded media: video, audio, and iframe

**Status:** Planned

Embedded media through `<video src="…">`, `<audio src="…">`, and `<iframe>` is
planned. Media path resolution will follow the same rules as images, including
relative-path and image-root-path handling, and dropping a media file into the
document will insert the corresponding element. Because `<iframe>` is interactive,
embedded frames will be wrapped with the `sandbox` attribute, isolating their
JavaScript from document content and local files; only a subset of script-based
embed code is expected to work. PDF embedding is not supported. Until embedded
media lands, these tags remain off the rendered allow-list and display as escaped
text.
