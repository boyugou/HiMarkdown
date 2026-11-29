# Security Policy

Hi Markdown renders untrusted `.md` files, including raw HTML blocks and
externally-sourced images, so rendering correctness has real security
implications (see the Security section of `CHANGELOG.md` for the sanitization
guarantees currently in place).

## Reporting a Vulnerability

Please report suspected security issues privately rather than opening a public
issue:

- Use the repository's [private security advisories](https://github.com/boyugou/HiMarkdown/security/advisories/new)
  form, or
- Open a regular issue only for non-sensitive hardening suggestions (for
  example, a defense-in-depth improvement with no working exploit).

Include the affected version, a minimal reproducing `.md` (or `.docx`/RTF/HTML
import) sample, and the observed vs. expected behavior. Reports are
acknowledged as soon as possible and coordinated disclosure is preferred over
an immediate public write-up while a fix is prepared.

## Scope

In scope: the Markdown parser, renderer, and all export/import paths (HTML,
PDF, RTF, Word, PNG, EPUB) across the macOS, iPadOS, and iOS apps — in
particular anything that could execute code, exfiltrate data, or escape the
app's sandbox/security-scoped file access when opening or exporting an
untrusted document.

Out of scope: the bundled third-party libraries' own upstream code (MathJax,
Mermaid — see `THIRD_PARTY_NOTICES.md`); report those directly to their
respective projects.
