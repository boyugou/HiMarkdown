/* Hi Markdown — self-contained, build-free internationalization.
 *
 * Design
 * ------
 * The English copy lives directly in index.html as the source of truth, so the
 * page is fully readable with JavaScript disabled and there is no flash of
 * untranslated content. This script is purely additive: it lets the page swap
 * to another locale at runtime.
 *
 * Adding a language is two steps, no build tooling required:
 *   1. Add an entry to LANGUAGES below ({ code, name, dir }).
 *   2. Drop a translation file at assets/i18n/<code>.json whose keys match the
 *      data-i18n keys in index.html (see assets/i18n/en.json for the full set).
 *      This step is optional: a registered locale with no JSON file (or one
 *      whose fetch fails) renders entirely in English via the per-key fallback,
 *      while still updating <html lang> and the switcher, so a language can be
 *      listed before it is translated.
 *
 * The English dictionary is inlined here rather than fetched so the default
 * locale works even when the page is opened from a file:// URL, where fetch of
 * a sibling JSON is blocked by the browser. Other locales are fetched lazily
 * over http(s); on a file:// origin only English is offered.
 *
 * Translatable nodes are tagged in the markup:
 *   data-i18n="key"            -> sets textContent
 *   data-i18n-html="key"       -> sets innerHTML (for copy with inline markup)
 *   data-i18n-aria-label="key" -> sets the aria-label attribute
 *
 * Selection precedence: ?lang= query param, then a stored preference, then the
 * browser's preferred languages, then English. The choice is persisted.
 */
(function () {
  "use strict";

  var STORAGE_KEY = "hi-markdown-lang";
  var DEFAULT = "en";

  // Language registry. English ships inline; every other entry is loaded from
  // assets/i18n/<code>.json on demand. A registered locale without a matching
  // JSON file renders entirely in English through applyDictionary's per-key
  // fallback (see selectLanguage), so a language can be listed before its
  // translation exists. Names are each language's own endonym. All entries are
  // left-to-right; the dir field carries a future right-to-left locale.
  var LANGUAGES = [
    { code: "en", name: "English", dir: "ltr" },
    { code: "zh", name: "简体中文", dir: "ltr" }
  ];

  // Inlined English strings. Keep in sync with assets/i18n/en.json; en.json is
  // the canonical reference translators copy from.
  var EN = {
    "nav.features": "Features",
    "nav.how": "How it works",
    "nav.export": "Export",
    "nav.reliability": "Reliability",
    "nav.docs": "Docs",
    "nav.changelog": "Changelog",
    "nav.github": "GitHub",
    "nav.github_aria": "View source on GitHub",
    "nav.language": "Choose language",
    "hero.eyebrow": "Native Markdown editor for macOS, iPadOS, and iOS",
    "hero.title": "Write Markdown.<br>See the document.",
    "hero.lede": "Hi Markdown renders headings, math, tables, and diagrams inline as you type — a single editing surface over a plain <code>.md</code> file, with no source-and-preview split and no proprietary format.",
    "hero.cta_secondary": "Read the docs",
    "hero.meta": "<a href=\"https://github.com/boyugou/HiMarkdown\">Open source</a> · <a href=\"https://github.com/boyugou/HiMarkdown/blob/main/LICENSE\">Apache 2.0</a> · macOS 15+",
    "download.mac_label": "Download for Mac",
    "features.heading": "One surface, the whole document",
    "features.intro": "Every construct renders in place. The text storage always holds the exact bytes on disk — rendering decorates the source, it never rewrites it.",
    "card.wysiwyg.title": "Inline WYSIWYG editing",
    "card.wysiwyg.body": "Markup is concealed or revealed around the caret as you move through the text. Bold, code, brackets, and link scaffolds pair as you type, and structured edits land as named undo steps.",
    "card.math.title": "Full-LaTeX math",
    "card.math.body": "Inline <code>$…$</code> and display <code>$$…$$</code> math render through a bundled engine that runs entirely on-device. Environments, custom macros, chemistry, and physics notation all typeset without a network connection.",
    "card.tables.title": "Tables you can edit in place",
    "card.tables.body": "Pipe tables render as a grid with per-column alignment. Tab between cells, insert and delete rows and columns, sort by a column, and reformat the raw pipes so they line up — including wide CJK characters.",
    "card.diagrams.title": "Diagrams from text",
    "card.diagrams.body": "A fenced diagram block renders as a flowchart, sequence, class, state, Gantt, pie, and many more diagram types — drawn in the editor and carried into export as self-contained inline graphics.",
    "card.code.title": "Code with syntax highlighting",
    "card.code.body": "Fenced code blocks highlight a broad set of languages with alias and case-insensitive matching. Optional line numbers and long-line wrapping toggle from settings or the View menu.",
    "card.outline.title": "Outline navigation",
    "card.outline.body": "A heading outline tracks the section that contains the caret. A status bar reports word and character counts that exclude markup, plus a reading-time estimate and a statistics popover.",
    "card.themes.title": "Themes, light and dark",
    "card.themes.body": "Built-in and user-editable color themes cover text, headings, links, code, and syntax tokens, with JSON import and export. Match the theme to the system appearance so light and dark switch with macOS.",
    "card.fast.title": "Fast on long documents",
    "card.fast.body": "Parse and render passes stay linear, benchmarked against deterministic 1, 5, and 10 MB documents covering prose, headings, lists, quotes, and fenced code, so editing stays responsive at length.",
    "card.touch.title": "Also on iPad and iPhone",
    "card.touch.body": "A dedicated touch app shares the same rendering and editing engine: a native document browser, an iPad split-view workspace, in-place table editing by touch, hardware-keyboard shortcuts, and Handoff between devices.",
    "how.heading": "How it works",
    "how.intro": "The source on disk and the document you read are the same characters. Nothing is hidden in a private container.",
    "how.step1.title": "It is your <code>.md</code> file",
    "how.step1.body": "Hi Markdown edits plain Markdown directly. The bytes it writes are the bytes you typed — portable to any other tool, with no lock-in.",
    "how.step2.title": "Rendering decorates the source",
    "how.step2.body": "Headings, emphasis, math, tables, and diagrams are drawn over the text as attributes and inline graphics. Move the caret in and the raw markup reveals itself for editing.",
    "how.step3.title": "Export when you are ready",
    "how.step3.body": "Produce a self-contained HTML page, a paginated PDF, an image, or a word-processor document — all from the same on-device pipeline.",
    "how.source_label": "Source on disk",
    "how.render_label": "What you see",
    "export.heading": "Export without leaving the app",
    "export.intro": "Five native export formats, produced entirely on-device with no external tools required.",
    "export.html.title": "HTML",
    "export.html.body": "A standalone HTML5 file with the stylesheet inlined. Math and diagrams are pre-rendered to inline graphics, so the page opens with no network access. Dangerous URL schemes and inline event handlers are stripped at the point of emission.",
    "export.pdf.title": "PDF",
    "export.pdf.body": "Paginated with print-aware margins and full page width. Colors are pinned light for paper, and code blocks, tables, quotes, images, math, and diagrams avoid splitting across page boundaries.",
    "export.docx.title": "Word (.docx)",
    "export.docx.body": "An Office Open XML document written through the system's native attributed-string serializer — headings, emphasis, lists, tables, and code, flattened to light colors.",
    "export.png.title": "PNG",
    "export.png.body": "A full-height image of the rendered document at a fixed width, pinned to light appearance and independent of the editor's zoom level.",
    "export.rtf.title": "RTF",
    "export.rtf.body": "Rich Text Format written natively for pasting into other editors that prefer styled text.",
    "export.css.title": "Custom export CSS",
    "export.css.body": "User-authored CSS is appended after the default stylesheet of every HTML-based export — HTML, PDF, PNG, and print — so its rules extend or override the defaults.",
    "reliability.heading": "Built to keep your work safe",
    "reliability.intro": "Plain files, coordinated access, and recovery that never resurrects edits you discarded.",
    "reliability.recovery.title": "Crash-resilient recovery",
    "reliability.recovery.body": "Autosave drafts let the app restore in-progress work after an unexpected quit, and discarded edits are never brought back. Failures are reported rather than hidden.",
    "reliability.access.title": "Coordinated, scoped file access",
    "reliability.access.body": "Reads and writes are coordinated, and access to user-selected files runs through security-scoped bookmarks — consistent with the macOS App Sandbox.",
    "reliability.fidelity.title": "Faithful to the original file",
    "reliability.fidelity.body": "Existing line endings and byte-order-mark state are preserved where supported. External changes are detected with an explicit prompt, and a Save As never silently mutates the original.",
    "reliability.plain.title": "Plain Markdown, always",
    "reliability.plain.body": "Files stay as plain <code>.md</code> on disk — no proprietary container, no cloud account, no server backend.",
    "footer.note": "A native Markdown editor for macOS, iPadOS, and iOS. Released under the Apache License 2.0.",
    "footer.fine": "Illustrations on this page are stylized mockups of the editor interface, not screenshots.",
    "footer.product_heading": "Product",
    "footer.project_heading": "Project",
    "footer.source": "Source on GitHub",
    "footer.issues": "Report an issue",
    "footer.license": "License (Apache 2.0)",
    "footer.privacy": "Privacy policy",
    "footer.support": "Support"
  };

  var dictionaries = { en: EN };

  function langMeta(code) {
    for (var i = 0; i < LANGUAGES.length; i++) {
      if (LANGUAGES[i].code === code) return LANGUAGES[i];
    }
    return null;
  }

  function isHttp() {
    return location.protocol === "http:" || location.protocol === "https:";
  }

  function storedLang() {
    try { return localStorage.getItem(STORAGE_KEY); } catch (e) { return null; }
  }

  function persist(code) {
    try { localStorage.setItem(STORAGE_KEY, code); } catch (e) { /* ignore */ }
  }

  function queryLang() {
    var m = /[?&]lang=([^&]+)/.exec(location.search);
    return m ? decodeURIComponent(m[1]) : null;
  }

  // Resolve the initial locale from query, storage, then browser preferences.
  function resolveInitial() {
    var available = LANGUAGES.map(function (l) { return l.code; });
    var candidates = [queryLang(), storedLang()].concat(
      (navigator.languages || [navigator.language || ""]).map(String)
    );
    for (var i = 0; i < candidates.length; i++) {
      var c = candidates[i];
      if (!c) continue;
      if (available.indexOf(c) !== -1) return c;
      var base = c.split("-")[0];
      if (available.indexOf(base) !== -1) return base;
    }
    return DEFAULT;
  }

  function applyDictionary(code) {
    var dict = dictionaries[code] || dictionaries[DEFAULT];
    var meta = langMeta(code) || langMeta(DEFAULT);

    document.documentElement.setAttribute("lang", meta.code);
    document.documentElement.setAttribute("dir", meta.dir || "ltr");

    function set(attr, apply) {
      var nodes = document.querySelectorAll("[" + attr + "]");
      for (var i = 0; i < nodes.length; i++) {
        var key = nodes[i].getAttribute(attr);
        var value = dict[key];
        if (value === undefined) value = dictionaries[DEFAULT][key];
        if (value !== undefined) apply(nodes[i], value);
      }
    }

    set("data-i18n", function (n, v) { n.textContent = v; });
    set("data-i18n-html", function (n, v) { n.innerHTML = v; });
    set("data-i18n-aria-label", function (n, v) { n.setAttribute("aria-label", v); });

    var current = document.querySelector(".lang-current");
    if (current) current.textContent = meta.name;
    markActiveOption(code);

    window.HiMarkdownI18n = { currentDictionary: dict, currentLanguage: meta.code };
    document.dispatchEvent(new CustomEvent("himarkdown:langchange", { detail: { code: meta.code } }));
  }

  function loadDictionary(code) {
    if (dictionaries[code]) return Promise.resolve(dictionaries[code]);
    if (!isHttp()) return Promise.reject(new Error("file:// origin"));
    return fetch("assets/i18n/" + encodeURIComponent(code) + ".json")
      .then(function (r) {
        if (!r.ok) throw new Error("HTTP " + r.status);
        return r.json();
      })
      .then(function (json) { dictionaries[code] = json; return json; });
  }

  function selectLanguage(code) {
    loadDictionary(code)
      .then(function () { persist(code); applyDictionary(code); })
      .catch(function () {
        // The locale is registered but its translation file is unavailable —
        // not yet translated (no JSON on the server), or fetch is blocked on a
        // file:// origin. Register an empty dictionary so every string resolves
        // through applyDictionary's per-key English fallback, and still honor
        // the choice: <html lang> and the switcher reflect the selected locale
        // while the copy renders in English. This is a graceful fallback, not a
        // dead click or a stick-on-the-previous-locale bug.
        dictionaries[code] = {};
        persist(code);
        applyDictionary(code);
      });
  }

  // ── Language switcher UI ────────────────────────────────────────────
  // Only shown when more than one locale is registered.

  var switcher, btn, menu;

  function markActiveOption(code) {
    if (!menu) return;
    var opts = menu.querySelectorAll(".lang-option");
    for (var i = 0; i < opts.length; i++) {
      var active = opts[i].getAttribute("data-lang") === code;
      opts[i].classList.toggle("is-active", active);
      opts[i].setAttribute("aria-selected", active ? "true" : "false");
    }
  }

  function buildSwitcher(initial) {
    switcher = document.querySelector(".lang-switcher");
    if (!switcher || LANGUAGES.length < 2) return;

    btn = switcher.querySelector(".lang-switcher-btn");
    menu = switcher.querySelector(".lang-switcher-menu");
    if (!btn || !menu) return;

    LANGUAGES.forEach(function (l) {
      var li = document.createElement("li");
      var a = document.createElement("button");
      a.type = "button";
      a.className = "lang-option";
      a.setAttribute("role", "option");
      a.setAttribute("data-lang", l.code);
      a.setAttribute("lang", l.code);
      a.setAttribute("dir", l.dir || "ltr");
      a.textContent = l.name;
      a.addEventListener("click", function () {
        selectLanguage(l.code);
        close();
        btn.focus();
      });
      li.appendChild(a);
      menu.appendChild(li);
    });

    function open() { btn.setAttribute("aria-expanded", "true"); menu.classList.add("is-open"); }
    function closeFn() { btn.setAttribute("aria-expanded", "false"); menu.classList.remove("is-open"); }
    close = closeFn;

    btn.addEventListener("click", function (e) {
      e.stopPropagation();
      btn.getAttribute("aria-expanded") === "true" ? closeFn() : open();
    });
    document.addEventListener("click", function (e) {
      if (!switcher.contains(e.target)) closeFn();
    });
    document.addEventListener("keydown", function (e) {
      if (e.key === "Escape") closeFn();
    });

    switcher.hidden = false;
    markActiveOption(initial);
  }

  var close = function () {};

  function init() {
    var initial = resolveInitial();
    buildSwitcher(initial);
    if (initial === DEFAULT) {
      applyDictionary(DEFAULT);
    } else {
      selectLanguage(initial);
    }
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
