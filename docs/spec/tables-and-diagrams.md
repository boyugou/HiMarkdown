# Tables and Diagrams

This document specifies how Hi Markdown handles tabular data and diagram-from-text
constructs. Tables are a fully supported Markdown table construct with rich in-place editing.
Diagrams are an editor-specific extension layered on fenced code blocks: a
`mermaid` block is rendered as a diagram both in the editor and on HTML export,
while the older single-purpose diagram engines (`sequence`, `flow`) and
additional diagram syntaxes are planned. Each feature below carries a **Status:** line of
`Supported`, `Partial`, or `Planned`. `Supported` means the behavior exists in the
current build; `Partial` means part of the behavior exists (typically export-only);
`Planned` means it is specified but not yet implemented. Throughout, Hi Markdown
treats the `.md` file as the source of truth — rendering and editing change how the
source is displayed and reshaped, never silently rewriting semantics.

## Tables

### Pipe table syntax

**Status:** Supported

Hi Markdown parses Markdown pipe tables. A table is a header row,
a delimiter row of dashes, and zero or more content rows, with cells separated by
the pipe character `|`. Leading and trailing pipes are optional. The header row
must have the same number of cells as the delimiter row; a content row with fewer
or more cells is padded or truncated to the header's column count on render.

```
| First Header | Second Header |
| ------------ | ------------- |
| Content cell 1 | Content cell 2 |
| Content cell 3 | Content cell 4 |
```

A single-row table (header plus delimiter, no content rows) is valid. A valid
table requires at least one column. Block-element boundaries (a blank line, a
heading, a fence) terminate a table during parsing.

#### Display and editing model

**Status:** Supported

In WYSIWYG, the grid stays visible as the caret moves. Clicking or tapping a cell
opens its in-place editor. **Tab** and **Shift+Tab** move between cells. On macOS,
inline formatting shortcuts apply to the cell being edited. The table toolbar
offers column alignment and Insert Row Below. Its Table actions menu includes
row and column changes, formatting, and sorting. In a narrow editor the menu
holds every command. Right-clicking a rendered grid opens actions for the
clicked row and column, including empty cells shown in shorter rows. Right-click
inside an active cell keeps the native text actions and adds a Table submenu.
Opening or dismissing either menu leaves the draft in place.

Long tables paint the rows visible in the editor, using the same geometry for
drawing, hit testing, and placing the cell editor. The height of the table can
grow without revealing pipe source. Source Code Mode shows the underlying
Markdown. The editor also shows pipe source for an exact match inside the table
or when the columns exceed the supported grid width. Headerless tables follow
the same editing rules.

A table that is wider than the text column shares out the width in this order:
whole words and numbers, short values such as `48 GB` on one line, longer tokens, and
prose. Text that may break after every character, such as Chinese, keeps lines of
at least four characters. When whole words do not fit, the table is drawn smaller,
down to 70 % and never with text below 11 pt. Only then do words break, the longest
first. A long token, such as a URL, breaks as needed and never makes the table smaller.
Native text layout handles languages without spaces and keeps composed
characters together. Row heights and cell hit targets follow the wrapped text
on macOS, iOS, and iPadOS.

Formatting such as bold, links, and code stays visible while editing a cell.
Cells show every inline format of a paragraph, also inside each other. Ruby text
and links by reference stay as Markdown there.
The start and end of the visible text stay formatted. Move into the Markdown
syntax or select a delimiter to reveal it. The first Delete or Backspace on a
concealed delimiter reveals and selects it, so a second press can remove it.
Inline formulas show editable LaTeX while the cell is open.

On macOS, the cell editor keeps the grid's font, column alignment, horizontal
padding, and row background. Text stays vertically centered when another cell
makes the row taller, and recenters as typing changes its wrapped height. It
uses the same wrapping policy as the grid. When the window width changes, the
cell editor and table toolbar follow the grid. The focused cell keeps its
vertical position in the viewport as the rows reflow, and a scroll during
resize updates that position. A theme change updates the active
cell's text, background, caret, and selection colors. Both operations keep the
native editor open, preserving its draft, selection, undo history, and
input-method composition.
Typing after scrolling away brings the active cell back into view. Long drafts
and input-method candidates can scroll within the cell's row.

On macOS, **Return** saves the cell and continues in the first editable text
after the table, past rendered blocks and Markdown markers. If no editable
text follows, it opens a writing line below the grid. **Escape** and
**Shift+Tab** from the first cell can reuse an existing blank paragraph.

On iOS and iPadOS, tapping a cell opens a wrapping native text view with the
grid's displayed font size, text color, padding, column alignment, and row shade.
Short text stays vertically centered; overflow scrolls inside the cell. Very
tall cells fit within the visible area above the keyboard, with the frozen
reading text concealed underneath. Rotation reflows the grid and keeps the
draft, selection, and input-method composition. Tapping within the editor places
the native caret without reopening the cell. Touching and holding a cell opens
it with the word under the finger selected. Opening another document saves the
open cell first.

While a cell is edited, the controls around the keyboard belong to the table: the
Table menu, the inline styles for the words of the cell, Previous Cell, Next Cell,
Undo and Redo, Cancel, and Done. The Table menu has the Mac's commands: insert a
row above or below, insert a column on the left or right, align the column, move
the row or column, and delete the row, the column, or the whole table. Choosing
the current alignment again clears it. Left and right are as displayed, also in a
right-to-left table. A new row or column opens its first empty cell, a moved cell
stays open where it went, and after a deletion the neighboring cell opens. The
cell's typing and the command are separate undo steps, and Undo in a cell without
typing goes on to the document.

Insert → Table makes three columns and two rows and opens the first header cell.

On the onscreen keyboard, **Return** starts a new line inside the cell.
Use the arrows above the keyboard to save the visible text and move to the
previous or next cell. They wrap across rows. In the last cell, the forward
arrow becomes a plus button that adds a row and opens its first cell.
**Done** saves the cell and **Cancel** discards the draft. Tapping another cell
saves the draft and opens the cell that was tapped, even when the row grows.
Typed and pasted line breaks are stored as `<br>` within the same Markdown row.

On a hardware keyboard, **Return** saves, **Shift+Return** inserts a line break,
and **Escape** discards the draft. **Tab** and **Shift+Tab** save and move
between cells. The input method handles these keys during text composition.
In the final cell, **Tab** or the accessory’s plus button saves the draft and
opens the next row in one edit. The plus button accepts any marked text first.
Undo reopens the original cell, and Redo restores the saved draft and opens
the first cell of the new row.

**Done** dismisses the keyboard. Hardware **Return** continues editing with the
keyboard available. In both cases, the next insertion point goes into the first
editable content after the table, past any generated blocks and Markdown
prefixes. If there is no editable content ahead, the editor prepares a blank
paragraph just below the table, reusing existing blank lines. The cell edit
and inserted line endings are one Undo step. Tapping away or closing the
document saves the cell alone.

#### Headerless tables

**Status:** Supported

As a lenient Markdown extension, a table whose first line is the delimiter row —
with no header line above it — is also recognized, provided at least one data row
follows. Column count and alignment are taken from the delimiter. This is a common
shape in generated Markdown.

```
|---|---|---|
| Content cell 1 | Content cell 2 | Content cell 3 |
```

A headerless table is frozen-presentation and in-place editable exactly like a
headed one: it always renders as a grid, clicking a cell opens an editor,
**Tab** / **Shift+Tab** move between cells (Tab past the last cell appends a row),
and the toolbar and Table menu structural commands (insert/delete row and column,
alignment, sort, Format Table) all engage. The only difference is presentation —
the rendered grid draws **no header band**: it starts directly at the first data
row rather than showing a permanently-blank header. No header is synthesized into
the visible grid or written back to the source, so the table stays headerless
through the UI; a header line is added only by typing one in Source Code Mode.

An explicit header row remains editable if all its cells are cleared. A
headerless table also keeps its grid when its first data row is empty. The
separator row confirms the table in both cases. Columns declared in that row
remain available for editing when a data row has fewer cells.

### Separator row and column alignment

**Status:** Supported

The delimiter row directly under the header sets each column's text alignment
through colons placed on the dash run:

| Delimiter | Alignment |
| --------- | --------- |
| `---` | default (left, no explicit marker) |
| `:---` | left |
| `---:` | right |
| `:---:` | center |

```
| Default | Left  | Right | Center |
| ------- | :---- | ----: | :----: |
| cell 1  | cell 2 | cell 3 | cell 4 |
```

When alignment is set through the editing UI, Hi Markdown writes the corresponding
colon markers into the delimiter row of the source. On HTML export, alignment is
emitted as a `style="text-align: …"` attribute on the column's cells, which theme
or custom CSS can still override.

### Inline markdown in cells

**Status:** Supported

Cell content is parsed as inline Markdown: emphasis (`*italic*`), strong
(`**bold**`), inline code (`` `code` ``), strikethrough (`~~strike~~`), links,
images, math (`$x^2$`), and the other inline constructs Hi Markdown supports all
render inside cells. A literal pipe inside cell text is written escaped (`\|`) so
it is not read as a cell boundary.

Opening a cell by clicking or tapping uses the text position in the rendered
grid to place the caret in its Markdown draft. This keeps the edit on the
selected text when the draft reveals delimiters or a link destination.


### Table editing commands

**Status:** Supported

A table can be authored by typing pipe syntax directly, or created and modified
through GUI affordances. The full editing command set is available from the Table
menu and from a right-click context menu on a table cell:

| Command | Effect |
| ------- | ------ |
| Insert Row | Insert an empty row below the current row. |
| Delete Row | Remove the current row. |
| Insert Column | Insert an empty column beside the current column. |
| Delete Column | Remove the current column. |
| Align Left / Center / Right / Clear | Set or clear the cursor column's alignment, rewriting the delimiter-row colons. |
| Delete Table | iPhone and iPad: remove the table and the blank line that set it apart. |
| Format Table | Align source-pipe widths so columns line up in the raw text, measuring width by East Asian display width so CJK and other wide characters stay aligned in a monospaced font. Alignment markers are preserved, and the command is idempotent on an already-aligned table. |
| Sort Column Ascending / Descending | Reorder content rows by the cursor column. Comparison is numeric when every cell in the column parses as a number; otherwise it is case-insensitive lexicographic. |

Selecting multiple columns and applying an alignment to all of them at once is
**Planned**.

### Keyboard navigation

**Status:** Supported

Within a table, **Tab** moves to the next cell and **Shift+Tab** to the previous
cell, wrapping across row boundaries. Pressing **Tab** in the last cell of the
last row appends a new empty row and opens it. The toolbar, Table menu and
context menu also offer row commands. Delete Line can remove a table row.

On Mac, **⌘Return** inserts a row below the active cell or pipe row. From
the header, the new row goes after the separator. The first cell takes focus.
In the grid, this shortcut and Tab in the final cell save the draft and insert
the row as one edit. Undo returns to the original cell and restores its text.
Redo restores both changes and puts the caret back in the new row.
**⌥Return** starts a line within the same cell.

In the macOS cell editor, **Up** and **Down** move the caret between wrapped
text lines. At the first or last visual line they move to the adjacent table
row in the same column, retaining the horizontal insertion position. At the
table edge they stay in the cell. An active text selection keeps native caret
movement. **Return** commits the cell and prefers editable text after the grid.
At the end of the document it opens a new paragraph below the table, reusing any
existing blank line. A single Undo restores the cell edit and the paragraph
break together. If the original grid had no nearby editable text, Undo reopens
the cell. **Escape** discards the draft and prefers text after the grid.
**Shift+Tab** from the first cell prefers text before the grid. A grid with no
surrounding editable text keeps the cell focused on Escape or Shift+Tab.
While an input method is composing text, it handles these keys so choosing a
candidate cannot prematurely commit the cell.

### Tables inside blockquotes

**Status:** Supported

A pipe table inside a blockquote (`> | a | b |`) renders as a grid inset past
the quote bar. Click or tap a cell to edit it in place on Mac, iPhone, or iPad.
Edits preserve the quote markers and line endings on other rows. On Mac, the
document caret steps over the grid, and Source Code Mode exposes the literal
pipe syntax.

### Focus toolbar

**Status:** Planned

When the caret is inside a table, a focus toolbar (table tooltip) appears anchored
above the table. Its controls expose the common shape operations without leaving
the keyboard-free path: a resize control (its far-left icon) for setting the table's
row and column count, and alignment icons for the active column. The resize control
offers a grid up to 6 columns by 10 rows; to exceed those bounds the user clicks the
row or column number and types an explicit count. Reordering a row or column by
clicking its top or left border and dragging it to a new position (drag & move) is
part of this surface. On MacBooks equipped with a Touch Bar, table operations are
also offered on the Touch Bar.

## Diagrams

Diagrams are not part of CommonMark; they are an editor extension that
interprets the body of a fenced code block according to the block's language
identifier. For maximum portability of plain Markdown, inserting a static image of
a diagram remains an alternative that needs no extension.

### Diagram enablement and export inclusion

**Status:** Supported

A `mermaid` fenced block is shown as a diagram in the editors and in exports.
Mermaid comes with the app, so a diagram needs no network, and one that names a
picture on the web is drawn without loading it. In the editor the diagram takes
the place of the block, and the caret in the block shows the source, on the Mac
with the diagram below it. A block with a mistake stays code, also in exports.

A diagram looks like the page around it. It has the colors of the theme and no
background of its own, and its text has the size of the text in tables. It is a
vector picture, sharp at every size. It becomes smaller when it is wider than the
text column, and it is never enlarged. When the theme changes, the old picture
stays until the new one is drawn. A diagram that names a theme itself, with a
directive or in its front matter, keeps that theme.

In HTML, PDF, PNG, and print the diagram is an inline `<svg>`, and in EPUB a PNG
picture. Exports show diagrams in the colors of a light page, or in those of the
theme with Export Using Current Theme. A web page that turns dark with the system
of its reader shows them on a light panel then.

### Mermaid blocks

**Status:** Supported

A fenced code block tagged with the `mermaid` language identifier holds a Mermaid
diagram. The diagram type is determined by the first keyword of the block body. The
diagram types below are specified for Mermaid support.

#### Flowchart / graph

```mermaid
graph LR
    A[Hard edge] --> B(Round edge)
    B --> C{Decision}
    C -->|One| D[Result one]
    C -->|Two| E[Result two]
```

Node shapes follow the bracket form — `[]` square, `()` round, `{}` decision — and
edges carry labels with `-->|label|`. A direction (`LR`, `TD`, …) follows the
`graph`/`flowchart` keyword.

#### Sequence diagram

```mermaid
sequenceDiagram
    Alice->>Bob: Hello Bob, how are you?
    alt is sick
    Bob->>Alice: Not so good :(
    else is well
    Bob->>Alice: Feeling fresh like a daisy
    end
    opt Extra response
    Bob->>Alice: Thanks for asking
    end
```

Uses `->>` arrows and `alt` / `else` / `opt` / `end` control blocks. Loops and link
styles are supported. This is distinct from the legacy `sequence` engine described
below.

#### Class diagram

```mermaid
classDiagram
    Animal <|-- Duck
    Animal : +int age
    class Duck {
        +String beakColor
        +swim()
    }
```

Inheritance with `<|--`, members and methods with visibility markers (`+`, `-`),
and `class { … }` member blocks.

#### State diagram

```mermaid
stateDiagram
    [*] --> Still
    Still --> [*]
    Still --> Moving
    Moving --> Crash
    Crash --> [*]
```

`[*]` marks start and end; `-->` is a transition.

#### Entity-relationship diagram (`erDiagram`)

Renders entities, their attributes, keys, and relationship cardinalities.

#### Gantt chart

```mermaid
gantt
    dateFormat  YYYY-MM-DD
    title Project schedule
    section A section
    Completed task : done, des1, 2014-01-06, 2014-01-08
    Active task    : active, des2, 2014-01-09, 3d
```

`dateFormat`, `title`, `section` groupings, and task entries with states (`done`,
`active`, `crit`), ids, dates, durations (`3d`, `24h`), and relative scheduling
(`after des2`). Gantt left padding is configurable (see below).

#### Pie chart

```mermaid
pie
    title Pie Chart
    "Dogs" : 386
    "Cats" : 85
    "Rats" : 150
```

A `title` and labeled numeric values.

#### Requirement diagram (`requirementDiagram`)

```mermaid
requirementDiagram
    requirement test_req {
        id: 1
        text: the test text.
        risk: high
        verifymethod: test
    }
    element test_entity {
        type: simulation
    }
    test_entity - satisfies -> test_req
```

`requirement` blocks (`id`, `text`, `risk`, `verifymethod`), `element` blocks
(`type`), and relationship edges such as `- satisfies ->`.

#### Git graph (`gitGraph`)

```mermaid
gitGraph
    commit
    branch develop
    checkout develop
    commit
    checkout main
    merge develop
    commit
```

`commit`, `branch`, `checkout`, and `merge` operations.

#### Mindmap

```mermaid
mindmap
  root((mindmap))
    Origins
      Long history
      ::icon(fa fa-book)
    Research
      On effectiveness<br/>and features
    Tools
      Pen and paper
      Mermaid
```

A root node (`root((…))`), nested indented children, icon directives (`::icon(…)`),
and inline `<br/>` line breaks in node text.

#### Other Mermaid diagram types

These additional Mermaid diagram types are supported. Their full grammar follows the
specification of Mermaid 13:

| Keyword / type | Purpose |
| -------------- | ------- |
| `timeline` | Chronological events grouped by period. |
| `quadrantChart` | Items plotted across a four-quadrant matrix. |
| `sankey-beta` | Flow magnitudes between nodes. |
| `journey` | User-journey stages with satisfaction scores. |
| `xychart-beta` | XY line / bar chart. |
| `C4Context` and others | C4 architecture diagrams (PlantUML-compatible syntax). |
| `block-beta` | Block diagrams. |
| `packet-beta` | TCP packet structure layout. |
| `kanban` | Task-status columns with tickets and assignments. |
| `architecture-beta` | Services, databases, and storage with grouped connections. |
| `radar-beta` | Multi-dimensional comparison (radar / spider chart). |
| `treemap-beta` | Hierarchical data as nested rectangles. |
| `zenuml` | Sequence diagrams in the syntax of ZenUML. |
| `venn-beta` | Set-overlap diagrams. |
| `ishikawa-beta` | Cause-and-effect (fishbone) diagrams. |
| `treeView-beta` | Folders and files as an indented tree. |

A message that says what is wrong in the source of a diagram is planned. Until
then, the block stays code.

### Legacy single-purpose diagram engines

These engines predate Mermaid and use their own grammars. They are distinct from
the Mermaid types of similar name.

#### Sequence (`sequence`)

**Status:** Planned

A fenced block tagged `sequence` renders a sequence diagram in the js-sequence
style, using simple arrows and `Note` directives. This is distinct from Mermaid's
`sequenceDiagram`.

```sequence
Alice->Bob: Hello Bob, how are you?
Note right of Bob: Bob thinks
Bob-->Alice: I am good thanks!
```

Arrows are `->` (solid) and `-->` (dashed). The sequence-diagram theme is selectable
through a CSS variable accepting `simple` (default) and `hand`.

#### Flowchart (`flow`)

**Status:** Planned

A fenced block tagged `flow` renders a flowchart in the flowchart.js style. This is
distinct from Mermaid's `graph` / flowchart syntax.

```flow
st=>start: Start
op=>operation: Your Operation
cond=>condition: Yes or No?
e=>end

st->op->cond
cond(yes)->e
cond(no)->op
```

Nodes are defined with `=>start`, `=>operation`, `=>condition`, `=>end`, then
connected with lines that carry conditional branches `cond(yes)` / `cond(no)`.

### Additional diagram syntaxes (DOT / PlantUML / UMLGraph)

**Status:** Planned

Rendering DOT, PlantUML, and UMLGraph diagrams is planned. Like Mermaid and math,
any such engine would render locally/offline (a bundled or on-device renderer);
the editor never sends document content to an external service.

### Diagram configuration

#### Global options via custom CSS variables

**Status:** Planned

Global Mermaid and sequence rendering options are exposed through custom CSS
variables. The variable names are Hi Markdown's own:

```css
:root {
  --mermaid-theme: default;            /* base, default, dark, forest, neutral */
  --mermaid-sequence-numbers: off;     /* on enables auto-numbered sequence messages */
  --mermaid-flowchart-curve: linear;   /* basis, natural, step */
  --mermaid-gantt-left-padding: 75;
  --sequence-theme: simple;            /* simple, hand — legacy sequence engine */
}
```

The Mermaid theme accepts `base`, `default`, `dark`, `forest`, and `neutral`. It
takes the place of the look described above. Setting `--mermaid-sequence-numbers: on` auto-numbers sequence-diagram
messages. The flowchart curve style accepts `linear` (default), `basis`, `natural`,
and `step`. The Gantt left padding takes a pixel value (e.g. `75`).

#### Diagram alignment

**Status:** Planned

Rendered diagrams can be left-aligned through custom CSS targeting the diagram
preview container:

```css
.diagram-preview { text-align: left; }
```

#### Inline per-diagram configuration

**Status:** Supported

A Mermaid `%%{init: …}%%` directive placed on the first line of a `mermaid` block
configures that single diagram, overriding the global options for that block only.

```mermaid
%%{init: {"theme": "forest"}}%%
graph TD
    A --> B
```

### Diagram actions

**Status:** Planned

Right-clicking a rendered diagram offers:

- **Save as image** — write the diagram to a file as SVG, PNG, or JPEG.
- **Copy** — place the rendered diagram on the clipboard.
- **Copy as HTML** — copy the diagram as HTML; hidden for block types that do not
  support an HTML representation.
- **Delete Diagram** — remove the diagram's fenced block from the source.

The Save Resource As action that saves embedded media to a separate file likewise
offers SVG, PNG, or JPEG for diagrams.
