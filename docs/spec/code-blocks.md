# Code Blocks

This document specifies how Hi Markdown handles code blocks: fenced and
indented code, the info string that selects a syntax-highlighting language, the
language set, and the presentation and authoring controls that surround a code
block. Throughout, code content is treated as opaque: the characters inside a
code block are never reinterpreted as Markdown, and the on-disk `.md` source is
never rewritten — every control described here changes only how the block is
displayed. Each feature carries a **Status:** line of exactly `Supported`,
`Partial`, or `Planned` describing its current implementation state.

## Block forms

### Fenced code blocks

**Status:** Supported

A fenced code block opens with a line whose first non-whitespace content is a
run of three or more backtick characters (```` ``` ````) and closes with a line
bearing a backtick run at least as long as the opener. Every line between the
fences is code. Pressing Return after typing an opening fence starts a block.

````text
```
plain, unhighlighted code
```
````

The closing fence must use the same fence character as the opener (backticks
close a backtick fence). A block left unclosed at end of document runs to the
end of the document.

The fences can be indented by up to three spaces. Exports and Copy Code Block
take the same indentation from the lines of code.

A fence can stand in a list item: below its text, or directly behind its marker.

````text
- ```swift
  let answer = 42
  ```
- The next item
````

The code ends with the item, at the first line of text that is indented less than
the text of the item, also when the closing fence is missing. In an item that
starts with a fence, text typed or pasted on a line without indentation gets the
indentation of the item. Return on an empty last line of the code, or behind it,
starts the next item. A fence behind a task checkbox is text.

### Indented code blocks

**Status:** Supported

A line indented by four or more spaces (outside of a list or other container
that already consumes the indentation) is an indented code block. In a list item,
the four spaces count from where the text of the item starts, and in a quote or a
callout from behind the `> ` markers. A line below code
with the same indentation is code too when it looks like a list item. Consecutive
indented lines, including blank lines between them, form a single block. The
four-space prefix is presentation indentation only and is not part of the code
content shown as the block's text.

```text
    indented code line one
    indented code line two
```

Indented code blocks take no language identifier and are rendered without
syntax highlighting.

### Block rendering

**Status:** Supported

Each code block draws as one rounded panel sized to its own content. An empty
```` ``` ```` pair has a small panel, so that the page shows the block. Two blocks
that follow each other are two panels, with the same space between them as
between code and text.

## Language selection

### Info string and language identifier

**Status:** Supported

The text after the opening backtick run is the fence info string. The language
identifier is the first whitespace-delimited token of the info string; any
remaining tokens are ignored for language selection. Matching is
case-insensitive.

````text
```swift
let greeting = "hello"
```
````

A fence with no info string, or with an info string whose first token names no
known language, renders as a plain unhighlighted code block. The info string is
never reinterpreted as Markdown.

On Mac, changing the language from the rendered block replaces only the first
token. It preserves spacing and options such as `title="Example"`. Choosing
Plain clears the token when there are no options and uses `text` when options
follow. Accepting a language suggestion with Return takes the caret to the
first line of code while preserving the existing code and options. For an empty
block it leaves a blank line ready to type into.

### Highlighted languages

**Status:** Supported

Syntax highlighting is applied when the language identifier matches one of the
supported languages. The currently supported set is:

- Swift
- Python
- JavaScript / TypeScript
- Go
- C / C++
- Java
- Kotlin
- C#
- PHP
- Rust
- SQL
- Ruby
- YAML
- TOML
- JSON
- Bash
- Markdown
- HTML
- CSS

### Additional highlighted languages

**Status:** Planned

The reference language set is intended to expand beyond the supported set above
to include, among others: TSX, Stylus, Julia, COBOL, ASN.1, Gherkin, SPARQL,
Crystal, Oz, Smalltalk, ABAP, Q, V (vlang), Forth, Dart, Stata, PostgreSQL,
Hive, SystemVerilog, Pascal, Smarty, YARA, Svelte, Modelica, structured text,
GNU assembler (gas), and URL. Until implemented, a fence naming any of these
renders as plain unhighlighted code.

### Language aliases

**Status:** Supported

Alternate spellings resolve to a canonical highlighter (matched
case-insensitively). Each highlighter accepts its common aliases, for example:
`py`/`py3`/`python3` (Python); `js`/`ts`/`jsx`/`tsx`/`node`/`mjs`/`cjs`
(JavaScript/TypeScript); `json5`/`jsonc` (JSON); `sh`/`shell`/`zsh`/`ksh`/
`console`/`shell-session` (Bash); `htm`/`xhtml`/`xml`/`svg` (HTML); `golang`
(Go); `rs` (Rust); `yml` (YAML); `ini` (TOML); `md`/`mkd`/`mdown` (Markdown);
and `cc`/`cxx`/`hpp`/`h++` (C/C++).

An alias for a language whose highlighter does not exist yet (`docker`, `batch`,
`systemverilog`, …) still renders as plain unhighlighted code until that
language is added.

### Language autocomplete

**Status:** Supported

While typing the language identifier after an opening fence, a completion list
of matching language names appears once the first character is entered (a bare
```` ``` ```` with no info string does not pop the list). The list filters by
the typed prefix and matches the canonical names and aliases of the highlighters
above; accepting an entry inserts the language name into the info string and
never alters anything else in the source.

### Default code language

**Status:** Partial

Settings → Appearance → Code Blocks can pre-assign a language to code blocks
inserted from the Format menu or the context menu. The setting writes the
language into the opening fence (for example, ```` ```swift ````) and leaves the
default empty for plain fences. Typed fences are deliberately not auto-mutated
yet; that path needs a separate undo/backspace design so hand-written source
never surprises the user.

## Presentation controls

These controls change only how a code block is displayed. They never alter the
Markdown source.

### Line numbers

**Status:** Supported

Code blocks can show presentation-only line numbers in their gutter. The toggle
lives in the Appearance settings and is also available from the
View > Code Blocks menu for quick per-writing-session adjustment. The numbers
are not part of the code content and are not written to the source.

### Language label

**Status:** Supported

A fenced block's language is shown as a small uppercase label in the panel's
bottom-right chrome (for example `SWIFT`), on both the macOS and iOS editors. It
is presentation-only — never written to the source — and is omitted for indented
code, a bare fence with no language, or a panel too narrow to seat the label
without crowding the code. The label never covers code: if the last line reaches
that corner, the label stands in the top-right corner, and it is left out if the
first line reaches that one as well. On macOS, clicking the label (or the empty
corner of an unlabeled block) opens a type-to-filter language picker
that rewrites the fence info string. The picker opens with the language of the
block selected and in view, so Return without a choice changes nothing.

### Long-line wrapping

**Status:** Supported

Long code lines can be wrapped within the panel rather than scrolled
horizontally. Wrapping is character-level (IDE-style soft wrap), so a long
unbroken token — a URL, path, or minified line — wraps to the next line instead
of overflowing the fixed-width panel. The toggle lives in the Appearance
settings and is also available from the View > Code Blocks menu. Wrapping is
presentation-only and does not insert line breaks into the source.

### Code block styles

**Status:** Planned

Style configuration options to customize the appearance (theming) of code
blocks are planned.

## Authoring controls

### Tab / Shift+Tab indentation

**Status:** Supported

Inside a fenced code block, Tab indents the selected lines by one unit (two
spaces) when several lines are selected — a single caret keeps the normal tab
insertion — and Shift+Tab outdents the line(s) the selection touches, removing
one indent unit (a two-space unit, or one leading space/tab). This acts only on
code-block *content*: the ``` fence lines are never indented, and Tab keeps its
default behavior in prose. Outside code blocks, Shift+Tab outdents Markdown list
items and blockquotes. Auto-indent of code-block contents from a menu entry is
not yet offered.

### Copy code content

**Status:** Supported

A "Copy Code Block" command copies the content of the fenced code block at the
caret — the lines between the fences, excluding the ``` delimiters and the
language info string — to the clipboard as plain text. It is a no-op when the
caret is not inside a fenced code block.

### Indent size

**Status:** Supported

A "Tab width" setting (Appearance → Code Blocks) controls how many spaces a
literal tab renders as within code blocks — 2, 4, or 8. It sets the code-block
paragraph's tab stop only; the source bytes are untouched, so the file still
contains the original tab characters.

## Nested fences via longer delimiters

**Status:** Supported

Per CommonMark, a code block whose own content contains a backtick fence
is wrapped in a longer run of backticks so the inner run does not close the
outer block. For example, a four-backtick fence encloses a body that itself
contains a three-backtick fence:

`````text
````
```python
print("inner fence stays literal")
```
````
`````

The outer fence closes only on a backtick run at least as long as its opener, so
the inner ```` ``` ```` is preserved as literal code content. The same rule
applies to tilde fences, which close only on a tilde run at least as long as
their opener.
