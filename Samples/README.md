# Samples

Real Markdown documents that show what Hi Markdown renders. Open the `.md` files
in the editor to see the features in place, or open the PDF to see exported
output without building anything.

- [Tidepool notebook](tidepool-notebook.md) is the field notebook pictured in the project README. Open it to edit the table and checklist or compare the rendered and source views.
- **`showcase.md`** — a guided tour of everything the editor renders: headings,
  the full inline family, lists and deep nesting, tables, code with syntax
  highlighting, inline and block math, diagrams, callouts, front matter, and raw
  HTML. It doubles as a rendering fixture — it deliberately packs constructs and
  complex nesting together so a regression has somewhere to show — and the test
  suite renders it to guard against layout regressions.
- **`showcase.pdf`** — `showcase.md` exported to PDF by Hi Markdown. It is a real
  artifact of the export pipeline, with math and diagrams pre-rendered offline,
  so you can see the rendered result directly.
- **`syntax-comparison.md`** — a compact sampler of common and extended Markdown
  syntax, handy for eyeballing how a given construct is displayed.

For the precise list of what renders and how, see
[`../docs/markdown-feature-reference.md`](../docs/markdown-feature-reference.md).
