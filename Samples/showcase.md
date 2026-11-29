---
title: Hi Markdown — Feature Showcase
author: Hi Markdown
tags: [showcase, reference, fixture]
description: A living tour of everything Hi Markdown renders, plus deep nesting for debug and review.
---

[toc]

# Hi Markdown — Feature Showcase

Welcome to **Hi Markdown**, a native macOS WYSIWYG editor for plain `.md` files.
Everything you see here is rendered *over* the original Markdown source — the
bytes on disk never change, so what you write is exactly what gets saved.

This document has two jobs:

1. An **introduction** — open it in the editor and scroll to see what is supported.
2. A **debug & review fixture** — it deliberately packs together every construct
   and a lot of *complex nesting*, so a rendering regression has somewhere to show.

> [!TIP]
> Click into any block to edit its source in place. Headings, lists, tables, math,
> and code render live; the markers reveal only where your caret sits. For raw
> source editing of a whole document, switch to **Source Code Mode**.

---

## 1. Headings

# H1 — ATX level 1
## H2 — ATX level 2
### H3 — ATX level 3
#### H4 — ATX level 4
##### H5 — ATX level 5
###### H6 — ATX level 6

Setext H1
=========

Setext H2
---------

## 2. Paragraphs and line breaks

A paragraph is one or more lines separated from its neighbours by a blank line.
This sentence and the next belong to the same paragraph because there is no
blank line between them.
This line follows a hard line break (two trailing spaces).  
And this one follows a backslash hard break.\
End of the paragraph.

## 3. Inline formatting

Plain, **bold**, __also bold__, *italic*, _also italic_, ***bold italic***,
~~strikethrough~~, `inline code`, ==highlighted==, H~2~O with a subscript, and
x^2^ with a superscript. Underline via <u>underlined</u>, a shortcut like
<kbd>⌘S</kbd>, a <mark>marked</mark> run, <ins>inserted</ins> text, and a
<samp>sample output</samp> span. Ruby annotation: <ruby>漢字<rt>かんじ</rt></ruby>.

Nested emphasis stress: **bold with _nested italic_ and `code` inside**,
*italic with **nested bold** inside*, ***all three together***,
==highlight with **bold** and a [link](https://example.com) inside==,
and a [**bold link**](https://example.com "tooltip title") for good measure.

Escapes keep punctuation literal: \*not italic\*, \`not code\`, \# not a heading,
and 1\. not a list item.

HTML entities are preserved for export: &copy; 2026, an em dash &#8212; here, and
a hex em dash &#x2014; there.

## 4. Inline math

Symbols and scripts render with Unicode: $E = mc^2$, $a_n + b_n$, and
$\alpha \leq \beta \leq \sum_{i=0}^{n} x_i$. Richer constructs route through the
bundled offline MathJax: a fraction $\frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$, a
radical $\sqrt[3]{x}$, a binomial $\binom{n}{k}$, chemistry $\ce{H2O + CO2 -> H2CO3}$,
and physics bra-ket $\braket{\psi}{\phi}$ — all baselined to the surrounding text.

## 5. Links, references, and the rest of the inline family

- Inline link: [Hi Markdown](https://example.com "with a title")
- Reference link: [reference style][ref] using a definition below
- Autolinks: <https://example.com>, bare https://example.com, www.example.com
- Email autolink: <hello@example.com> and bare hello@example.com
- Footnote reference[^note] and a second one[^long]
- Wikilink: [[Another Page]] and an aliased [[Another Page|friendly label]]
- Hashtags: #markdown and a nested #docs/showcase
- Emoji: :smile: :rocket: :books:

[ref]: https://example.com/reference "Reference definition title"

## 6. Blockquotes and alerts

> A single-line blockquote.

> A multi-line blockquote.
> The second line stays inside the same quote.
>
> > A nested blockquote, one level deeper.
> >
> > > And a third level, with **bold** and `code` inside the quote.

The five alert callouts:

> [!NOTE]
> Useful information that users should know, even when skimming.

> [!TIP]
> Helpful advice for doing things better or more easily.

> [!IMPORTANT]
> Key information users need to know to achieve their goal.

> [!WARNING]
> Urgent info that needs immediate user attention to avoid problems.

> [!CAUTION]
> Advises about risks or negative outcomes of certain actions.

A multi-line callout that mixes content (a stress case for the partial-render
window — every body line's `>` must reveal together when the caret enters):

> [!IMPORTANT]
> This callout spans several body lines and embeds other constructs:
>
> - a bullet with **bold** and a [link](https://example.com)
> - a bullet with inline math $\sum_{i=1}^{n} i = \frac{n(n+1)}{2}$
>
> ```python
> def inside_a_callout():
>     return "fenced code lives inside the quote too"
> ```
>
> Final body line after the embedded code block.

## 7. Lists

### 7.1 Unordered, ordered, and task lists

- Unordered with a dash
* Unordered with an asterisk
+ Unordered with a plus

1. Ordered, period style
2. Second item
3. Third item

1) Ordered, parenthesis style
2) Second item

- [x] A completed task
- [ ] An open task
- [ ] Another open task

### 7.2 Deep, mixed nesting

1. Top-level ordered item
   - Nested unordered child
     - Grandchild
       - [ ] Great-grandchild task
       - [x] Done great-grandchild
         1. Ordered at depth five
         2. Second at depth five
   - Back to the second child
2. Second top-level item
   1. Ordered child
      - Unordered grandchild with `inline code`
      - Grandchild with inline math $x_i^2$

### 7.3 A list item that contains block content

1. An ordered item whose body holds several blocks:

   A continuation paragraph inside the list item.

   ```swift
   // A fenced code block nested inside a list item
   func nested() -> Int { 42 }
   ```

   | Inside | A List |
   | ------ | ------ |
   | a      | b      |

   > A blockquote nested inside the same list item.

   - And a sub-list closing it out.

2. The next top-level item resumes here.

### 7.4 Definition list

Markdown
: A lightweight markup language for writing structured text.
: Created by John Gruber, with later community extensions.

WYSIWYG
: "What You See Is What You Get" — the rendered result matches the output.

  A second paragraph inside the same definition, indented under the term.

## 8. Code blocks

Fenced with language-aware highlighting:

```swift
struct Point: Equatable {
    let x, y: Double
    func distance(to other: Point) -> Double {
        ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
    }
}
```

```python
def fib(n: int) -> int:
    a, b = 0, 1
    for _ in range(n):
        a, b = b, a + b
    return a
```

```javascript
const debounce = (fn, ms) => {
  let t;
  return (...args) => { clearTimeout(t); t = setTimeout(() => fn(...args), ms); };
};
```

```rust
fn main() {
    let nums = vec![1, 2, 3];
    let sum: i32 = nums.iter().sum();
    println!("sum = {sum}");
}
```

```sql
SELECT name, COUNT(*) AS n
FROM events
GROUP BY name
HAVING COUNT(*) > 10
ORDER BY n DESC;
```

```json
{ "name": "Hi Markdown", "version": 1, "features": ["math", "tables", "mermaid"] }
```

```yaml
service: hi-markdown
ports:
  - 8080
  - 8443
```

```bash
#!/usr/bin/env bash
set -euo pipefail
for f in *.md; do echo "rendering $f"; done
```

An indented (four-space) code block:

    indented code block
    no language, no Markdown reinterpretation
    line three

## 9. Tables

Alignment from the separator colons:

| Left | Center | Right |
| :--- | :----: | ----: |
| a    | b      | c     |
| longer cell | mid | 42 |

A table whose cells carry inline formatting, code, links, and math:

| Feature | Example | Status |
| ------- | ------- | :----: |
| Bold | **strong** | ✅ |
| Code | `let x = 1` | ✅ |
| Link | [docs](https://example.com) | ✅ |
| Math | $e^{i\pi} + 1 = 0$ | ✅ |

A header-less table (separator row first — a lenient extension):

| --- | --- |
| no | header |
| band | above |

## 10. Thematic breaks

Three different spellings, each a horizontal rule:

---

***

___

## 11. Math blocks

Native grid layout for matrix and cases families:

$$
\begin{pmatrix}
a & b \\
c & d
\end{pmatrix}
\begin{pmatrix}
x \\
y
\end{pmatrix}
=
\begin{pmatrix}
ax + by \\
cx + dy
\end{pmatrix}
$$

$$
f(x) =
\begin{cases}
x^2 & \text{if } x \geq 0 \\
-x  & \text{if } x < 0
\end{cases}
$$

Rendered through MathJax (radicals, alignment, integrals):

$$
\int_{-\infty}^{\infty} e^{-x^2}\,dx = \sqrt{\pi}
$$

$$
\begin{aligned}
(a + b)^2 &= a^2 + 2ab + b^2 \\
(a - b)^2 &= a^2 - 2ab + b^2
\end{aligned}
$$

A fenced block tagged `math` (the fenced-math convention) is treated as display math:

```math
\nabla \cdot \vec{E} = \frac{\rho}{\varepsilon_0}
```

Every display block is numbered automatically in document order; `\label` and
`\tag` set an explicit anchor, and `\ref`/`\eqref` resolve it from anywhere in
the document:

$$
E = mc^2 \label{massenergy}
$$

Mass-energy equivalence, equation $\ref{massenergy}$ above.

## 12. Diagrams (Mermaid)

```mermaid
flowchart TD
    A[Type Markdown] --> B{Caret inside a block?}
    B -- yes --> C[Reveal the source]
    B -- no --> D[Show the rendered view]
    C --> E[Edit in place]
    D --> E
```

```mermaid
sequenceDiagram
    participant U as User
    participant E as Editor
    U->>E: Type $$ ... $$
    E-->>U: Render math preview below
```

## 13. Raw HTML blocks

A collapsible section passes through verbatim to HTML export:

<details>
<summary>Click to expand implementation notes</summary>

Inside the details block you can write more prose. On HTML export this becomes a
native disclosure widget.

</details>

<figure>
  <figcaption>A figure with a caption, emitted verbatim on export.</figcaption>
</figure>

## 14. Front matter and metadata

This document opens with a YAML front-matter block (the `--- … ---` at the very
top), rendered as de-emphasized metadata. TOML (`+++ … +++`), HTML comments, the
`[toc]` directive above, and reference definitions like `[ref]` are all treated
as metadata too.

<!-- This is an HTML comment: hidden in the rendered view, kept in the source. -->

## 15. Grand nesting finale

A blockquote that contains a heading, a list with a task and a table, a code
block, an alert, and inline math — many layers at once:

> ### Quoted heading
>
> 1. First quoted step with **bold** and $\theta = \frac{\pi}{4}$
>    - [x] a checked sub-task
>    - [ ] an open sub-task with `code`
> 2. Second quoted step holding a table:
>
>    | k | v |
>    | - | - |
>    | 1 | one |
>    | 2 | two |
>
> ```go
> package main
> func main() { println("quoted code block") }
> ```
>
> > [!WARNING]
> > An alert nested inside the blockquote, with its own list:
> >
> > - watch the markers reveal as one unit
> > - even across multiple body lines

Footnotes collected at the end:

[^note]: A short footnote definition. Hover the reference to preview it.
[^long]: A longer footnote that spans a sentence or two, demonstrating that a
    definition can carry more than a few words and still render on hover and in
    the exported HTML.
