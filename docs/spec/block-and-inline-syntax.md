# Block and Inline Syntax

This document is the target specification for Hi Markdown's block and inline
(span) syntax: the headings, paragraphs, blockquotes, lists, footnotes, table
of contents, alerts, thematic breaks, front matter, emphasis families, links,
autolinks, emoji, and escapes the editor understands and renders. The base
dialect is CommonMark plus the common extensions (tables, task lists,
strikethrough, autolinks, and alert callouts), built on the original John
Gruber Markdown specification; minor incompatibilities with that extended
dialect are acceptable.

Code, math, tables, images, and raw HTML have their own sibling specs and are
not covered here.

A single invariant governs every feature below: **source fidelity**. The text
storage always equals the original `.md` source. Rendering hides, dims, or
reveals markup via display attributes and attachments; it never substitutes the
underlying characters. Anything not described in these specs is rendered as
plain text rather than being silently altered.

Each feature carries a **Status** line: `Supported` (confirmed in the current
capability docs), `Partial` (some but not all of it works — the gap is named),
or `Planned` (not yet built).

---

## Block Elements

### Headings

**Status:** Supported

Headings come in two forms, both levels 1–6.

ATX headings use 1–6 leading hash (`#`) characters at the start of a line,
followed by the title content. The number of hashes is the heading level.

```
# This is an H1

## This is an H2

###### This is an H6
```

For a Setext heading, put a line of equal signs below the title for level 1
or a line of hyphens for level 2. A title can span several lines.

```
This is an H1
=============

This is an H2
-------------
```

In the visual editor, Return splits a title into a heading and a paragraph.
Press Backspace at the start of the paragraph to join the text again. The
underline stays with the heading.

Type one to six `#` markers followed by a space to start an ATX heading.
The line takes the size of the heading with the space. An empty heading keeps its
markers visible when editing or moving to another paragraph; they give way to the
title as you add text. A heading stands apart by its size, its weight, and the space
around it, without a line below it. Keyboard shortcuts ⌘1 through ⌘6 set heading levels 1–6.

#### Heading anchors and slugs

**Status:** Supported

Each heading carries an `id` slug anchor on HTML export,
deduplicated when two headings produce the same slug. The slug lowercases the
heading text, keeps letters and digits, and collapses every run of other
characters (whitespace, punctuation, dashes) to a single hyphen, with no
leading or trailing hyphen — so `## A – B — C` slugs as `a-b-c`. Repeated slugs
get a `-1`, `-2`, … suffix; a heading with no alphanumerics becomes `section`.
Link and image URLs in the heading are stripped first, so `## See [docs](url)`
slugs as `see-docs`.

### Paragraphs and line breaks

**Status:** Supported

A paragraph is one or more consecutive lines of text. In the `.md` source,
paragraphs are separated by two or more blank lines; in the editor a single
blank line (one Return press) creates a new paragraph.

A hard line break within a paragraph is produced by ending the line with two
trailing spaces or a trailing backslash; an explicit `<br/>` tag is also
honored. There is a break only where the text goes on in the next line. At the
end of a text, a backslash is an ordinary character, and exports show nothing for
the two spaces. Shift + Return inserts the two-space hard-break form while preserving
the document's current line ending. Inline formatting carries across a single
line break: a span wrapped over two source lines keeps its formatting.

```
First line with a hard break  
Second line, same paragraph.

A new paragraph after a blank line.
```

### Blockquotes

**Status:** Supported

Blockquotes use a leading `>` character (email style). Typing `>` followed by
content creates a quote block. Nested blockquotes are created by adding
additional `>` levels. A blockquote may contain multiple paragraphs, separated
internally by a `>` on an otherwise blank line. A blank line inside a blockquote
opens a new paragraph within it on HTML export.

A line of text directly below a quote belongs to it without a `>` of its own only
when it goes on with text. Below an empty `>` line, a heading, a divider, a table,
or code, it is a paragraph of its own.

```
> This is a blockquote with two paragraphs. This is the first paragraph.
>
> This is the second paragraph.

> This is another blockquote with one paragraph.
```

### Alerts / callouts

**Status:** Supported

A blockquote whose first line is one of five alert markers renders as a colored
alert callout: `> [!NOTE]`, `> [!TIP]`, `> [!IMPORTANT]`, `> [!WARNING]`, or
`> [!CAUTION]`. The marker line is followed by the blockquote body lines.

```
> [!NOTE]
> Useful information that users should know.

> [!WARNING]
> Critical content demanding immediate attention.
```

Alerts are always recognized (there is no enable/disable preference). The
Paragraph > Alert submenu provides menu-only commands for all five alert kinds;
each command toggles the selected paragraph range into or out of the matching
blockquote callout, preserving the underlying Markdown source. On HTML export
an alert gains a tinted background and a colored type label ("Note", "Tip", …)
emitted via CSS `::before`, and renders embedded tables, lists, math, fenced
code, thematic breaks, and nested blockquotes as their proper containers.

**Planned:** custom-CSS relabeling of the exported alert headings for
internationalization.

### Lists

**Status:** Supported

Unordered lists use a leading list marker followed by a space. The marker may be
`*`, `+`, or `-`; all three are interchangeable.

```
*   Red
+   Green
-   Blue
```

Ordered lists use a number followed by either a period (`1.`) or a closing
parenthesis (`1)`) and a space. Both delimiters are accepted.

```
1.  Red
2.  Green
3.  Blue

1)  Red
2)  Green
3)  Blue
```

Lists nest to any depth; bullets are styled by depth and items indent
progressively. Return continues the list at the current nesting depth,
incrementing ordered numbers; Return on an empty item outdents one level and
exits the list at the top.

On HTML export, lists follow CommonMark loose/tight semantics per list element:
a list whose items are separated by blank lines, or any of whose items has a
blank line between two of its blocks, wraps each item's text in `<p>`; a list with
no internal blanks stays tight (bare `<li>`). An outer list can be loose while a
nested sublist stays tight, and vice versa. An unindented soft-wrap of an item's
first paragraph merges into the item text with a soft break rather than a
separate `<p>`.

A heading can stand directly behind a list marker, as in `- ## Title`. The editor
draws the title in the style of the heading behind the bullet or the number, and
every export writes a heading in the item. Backspace at the start of the title
removes the `##` and keeps the item. The outline lists only headings outside of
lists and quotes.

### Task lists

**Status:** Supported

Task lists are lists whose items carry a checkbox placed immediately after the
list marker: `[ ]` (incomplete) or `[x]` (complete). Clicking the checkbox
toggles the item's state. Both bulleted and numbered items support checkboxes.
Item text may contain normal inline formatting. Applying Task List to a
numbered item keeps its number and delimiter.
On Mac, checkboxes align with the body font’s x-height. The same target is used
for the pointing hand, click, and accessibility action, including inside a
blockquote. Completed items use the font’s strikethrough.

```
- [ ] a task list item
- [ ] item with normal **formatting**
- [x] completed

1. [ ] Collect samples
2. [x] Label bottles
```

### Footnotes

**Status:** Supported

Write a footnote reference as `[^identifier]` and its definition as
`[^identifier]: footnote text` elsewhere in the document. Give each definition a
unique, nonempty identifier without square brackets or line breaks. Use the
same identifier in its references. Definition text can contain inline
formatting. The page shows a raised number for each reference and beside each
note. Notes count in the order in which the text first refers to them, whatever
their identifiers are, and every export uses the same numbers. The identifier
shows while the caret is in it, for a reference without a definition, and for a
definition that nothing refers to.

Hover over a footnote to preview its content, or Cmd-click to
navigate between a reference and its definition. On Mac, Cmd-click the
definition marker to return to the reference you followed. Several footnote
visits can be retraced in order. A definition opened directly leads to the
first reference.
Format > Insert > Footnote inserts the next numeric reference and appends
its definition. Exports omit unused footnotes. In HTML and EPUB, each footnote
links back to every place it was cited.

```
You can create footnotes like this[^fn1] and this[^fn2].

[^fn1]: Here is the *text* of the first **footnote**.
[^fn2]: The second footnote.
```

### Table of contents

**Status:** Supported

Both the `[toc]` directive (case-insensitive) and the Azure DevOps `[[_TOC_]]`
marker are recognized on their own line. In WYSIWYG the directive displays a
nested list that navigates to the document headings. On Mac, moving the pointer
over an entry’s title underlines it and shows a pointing hand. Clicking the
title places the heading near the top of the editor with its section below.
The sidebar outline, heading shortcuts, and local heading links use that same
reading position, including in Typewriter Mode. The sidebar outline can also
filter headings. HTML export links each entry to its heading anchor.

### Thematic breaks (horizontal rules)

**Status:** Supported

A line containing only `---`, `***`, or `___` renders as a horizontal rule.
Entering one of these on a blank line and pressing Return draws the rule. A
`---\n\n---` sequence renders as two horizontal rules rather than being
mis-detected as an empty front-matter block.

```
---

***

___
```

### Front matter and metadata

**Status:** Partial

A metadata block at the very top of the document is recognized as front matter
and rendered as de-emphasized metadata. YAML front matter is delimited by `---`
fences; TOML front matter is delimited by `+++` fences. The block must be
contiguous: a blank line between the fences disqualifies the candidate, so a
document that opens with a `---` thematic break followed by prose keeps its
`<hr>` instead of having its first sections swallowed as raw metadata. Entering `---` at the
top of the document and pressing Return introduces the YAML block. HTML
comments, reference link/image definitions, and the `[toc]` directive likewise
render as de-emphasized metadata.

```
---
title: My Document
date: 2026-05-25
---
```

Front matter, fenced code, display math (`$$`), HTML comments, and raw HTML blocks
each run from their opener to their closer, and the first opener wins: a line that
would open another of these inside an open one is content of the open block, never
a block of its own. A comment can therefore wrap a fenced code block, a `$$` block
can contain a fence (and an unclosed one swallows the fences below it, as an
unclosed fence swallows everything below), and a fence can contain `$$` or `<!--`
lines as code. An HTML comment with no closing `-->` is ordinary text, and a raw
HTML block ends at the first blank line however many other openers it holds.

The three-dot (`...`) YAML document-termination marker is **Supported** as an
alternative terminator for a `---`-opened front-matter block (a `+++` TOML block
still closes only on `+++`).

---

## Inline (Span) Elements

Span elements are parsed and rendered as the user types. Moving the cursor into
the middle of a rendered span expands it back into its Markdown source for
editing. Every inline element keeps its look inside every other one, in the
editor and in each export: emphasis inside strong (and the reverse) merges both
font traits, and links, bare addresses, images, escapes, inline HTML tags, code,
math, strikethrough, highlight, sub/superscript, footnote references, and emoji
shortcodes render inside emphasis, a link text, or a tag.
`MarkdownNestedInlineFormatsTests` checks all pairs. Two constructs keep their
content literal: code, and the address of a link. The tildes of
`https://example.com/~me~/` belong to the address.

Adjacent same-marker runs do not split: `**a****b**` renders as one strong run
containing the literal inner `****`, identically in the editor and the HTML
export. This diverges from CommonMark's two adjacent strong runs; both
surfaces agree, so what is seen is what exports.

The parser gives each line one container marker. In a quote, the editor shows
headings, list items, tasks, and code of the quote in their own form. In a list
item, it does so for headings and code. Other blocks that start on the line of a
list marker, such as `- > quote` or `- - item`, keep the style of the item and show
the inner marker as text. The HTML export emits the structural form of blocks in a quote.

### Emphasis (italic)

**Status:** Supported

A single `*` or `_` around text produces emphasis (`<em>`). Following common Markdown convention,
underscores inside a word are not treated as emphasis, to accommodate code and
names. The `*` marker is the recommended form.

```
*single asterisks*
_single underscores_
```

Intraword `_` is ignored: `wow_great_stuff` and `do_this_and_do_that` are not
emphasis. Delimiters respect CommonMark whitespace flanking, so `2 * 3 * 4`
stays literal. Unicode whitespace and punctuation determine whether each run
can open or close. Ambiguous runs follow CommonMark's rule of three; for example,
`*one**two*` is one italic span whose content includes the literal `**`.
Markers inside inline code or math do not participate in emphasis pairing.

### Strong (bold)

**Status:** Supported

A double `**` or `__` around text produces strong emphasis (`<strong>`). The
`**` marker is the recommended form.

```
**double asterisks**
__double underscores__
```

### Strong emphasis

**Status:** Supported

Triple markers produce combined strong emphasis.

```
***both bold and italic***
```

Asymmetric mixed-marker nesting where the closing run covers both delimiters
(`**x *y***`, `*x **y***`) renders as nested HTML on export.
Adjacent spans such as `**bold***italic*` keep separate bold and italic styles
and conceal only their own markers. Triple markers export as
`<em><strong>…</strong></em>`.

### Strikethrough

**Status:** Supported

Text wrapped in double tildes is rendered struck through (strikethrough).
The delimiters respect CommonMark whitespace flanking, so `a ~~ b ~~ c` stays
literal. A single tilde in the text is a character: `~~5~6 days~~`.

```
~~Mistaken text.~~
```

### Highlight

**Status:** Supported

Text wrapped in double equals is rendered as highlighted (marked) text. The
delimiters respect CommonMark whitespace flanking, so `a == b == c` stays
literal. A single `=` in the text is a character: `==x = 1==`. The Highlight
command (⇧⌘H) wraps the selection and toggles off when re-invoked on
already-wrapped text.

```
==highlighted text==
```

### Subscript

**Status:** Supported

Content wrapped in single tildes renders as subscript. The content may not
contain spaces (subscript spans run to the next tilde over non-whitespace
characters).

```
H~2~O
X~long_text~
```

### Superscript

**Status:** Supported

Content wrapped in single carets renders as superscript.

```
X^2^
```

### Links

**Status:** Supported

Link text is delimited by square brackets. An inline link places the URL in
parentheses immediately after the closing bracket, with an optional quoted title
after the URL.

```
This is [an example](http://example.com/ "Title") inline link.

[This link](http://example.net/) has no title attribute.
```

On Mac, Cmd-click opens web links in the default browser and Markdown links
inside the workspace in Hi Markdown. Use ⌘K to edit an existing link. The link title appears in
the tooltip. Open Link and Copy Link Address are available from the Format menu
and context menu.

#### Internal (bookmark) links

**Status:** Supported

An internal link targets a heading within the document, using the heading's slug
anchor as the href, prefixed with `#`. Cmd-click jumps to the referenced
heading. A percent-encoded anchor and its literal spelling identify the same
heading.

```
[this link](#block-elements)
```

On Mac, a local link such as `filename.md#header` opens the document in the
current window and reveals the heading. Hi Markdown activates the existing
tab if the file is already open. When a heading is missing, the target document
still opens.

#### Reference links

**Status:** Supported

A reference-style link uses a second set of square brackets containing a label,
with the label defined elsewhere in the document as `[label]: URL "Optional
Title"`. Reference definitions may appear anywhere in the document, but not
directly below a line of text. The address and the title can each be on the next
line. A line with any other text behind the address is ordinary text.

```
This is [an example][id] reference-style link.

[id]: http://example.com/  "Optional Title Here"
```

#### Implicit reference links

**Status:** Supported

Reference links resolve in all three CommonMark forms against a
`[label]: url` definition: full (`[text][label]`), collapsed
(`[Google][]`, reusing the text as the label), and shortcut (`[Google]`).

```
[Google][]
[Google]

[Google]: http://google.com/
```

### Autolinks

**Status:** Supported

A URL wrapped in angle brackets is rendered as a link. Bare URLs and `www.`
hosts are also automatically linked without angle brackets (`www.` links resolve
to `http://…`). An email address in angle brackets or bare is linked with a
`mailto:` scheme.

Chinese, Japanese, Korean, and Thai text needs no space beside an address:
`请访问https://example.com，然后` links `https://example.com`. A bare address
ends at a fullwidth mark, a curly quote, a dash, or an ellipsis. Letters of any
script stay part of its path, as in `https://zh.wikipedia.org/wiki/中文`.

```
<https://www.example.com>
https://example.com
www.google.com
<a@b.com>
a@b.com
```

A preference to disable automatic recognition of bare URLs is **Supported**:
the Markdown settings tab's "Detect bare URLs and emails" toggle, when off,
leaves `[title](url)` and `<url>` syntax still producing links while bare
`https://example.com`, `www.…`, and bare email addresses stay plain text.

### Emoji

**Status:** Supported

Shortcode emoji use `:name:` syntax. An autocomplete helper appears after typing
`:` plus the start of an emoji name. Direct UTF-8 emoji entry via the system
Emoji & Symbols picker is also supported.

```
:smile:
```

### Escapes

**Status:** Supported

A backslash before a punctuation character renders that character literally
rather than as a Markdown delimiter, so `\*` produces a literal asterisk. A
backslash-escaped delimiter inside emphasis (`*a\*b*`) binds to the character it
escapes, so the surrounding span covers the whole run.

```
\*this text is surrounded by literal asterisks\*
```
