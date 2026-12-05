/* The HTML supplies the English copy even offline. Localized dictionaries
   live beside this script and are loaded only when that language is used. */
(function () {
  "use strict";

  const switcher = document.querySelector(".lang-switcher");
  const select = switcher?.querySelector("select");
  if (!select) return;
  const languages = Array.from(select.options, option => option.value);
  const storageKey = "hi-markdown-lang";
  const dictionaryBase = new URL("i18n/", document.currentScript.src);
  const pageURL = new URL(location.href);
  const localizedPages = ["index.html", "support.html", "./"].map(path => new URL(path, pageURL).pathname);
  const translations = [
    ["data-i18n", "textContent"],
    ["data-i18n-html", "innerHTML"],
    ["data-i18n-alt", "alt"],
    ["data-i18n-aria-label", "ariaLabel"]
  ];
  const english = {};
  const entries = [];
  for (const [attribute, property] of translations) {
    for (const node of document.querySelectorAll("[" + attribute + "]")) {
      const key = node.getAttribute(attribute);
      english[key] = property === "ariaLabel" ? node.getAttribute("aria-label") : node[property];
      entries.push({ node, key, property });
    }
  }
  const dictionaries = new Map([["en", english]]);
  let current = "en";
  let selection = 0;

  function storedLanguage() {
    try { return localStorage.getItem(storageKey); } catch { return null; }
  }

  function resolveLanguage() {
    const candidates = [pageURL.searchParams.get("lang"), storedLanguage(), ...(navigator.languages || [navigator.language])];
    for (const candidate of candidates) {
      const language = (candidate || "").toLowerCase().split("-")[0];
      if (languages.includes(language)) return language;
    }
    return "en";
  }

  function apply(code, carryLanguage) {
    const dictionary = dictionaries.get(code);
    for (const { node, key, property } of entries) {
      const value = dictionary[key] ?? english[key];
      if (property === "ariaLabel") node.setAttribute("aria-label", value);
      else if (node[property] !== value) node[property] = value;
    }
    document.documentElement.lang = select.querySelector('option[value="' + code + '"]').lang;
    current = select.value = code;
    if (carryLanguage) {
      // A shared link or a browser with storage disabled must keep its language
      // when the visitor moves between the landing page and installation guide.
      for (const link of document.querySelectorAll("a[href]")) {
        if (link.getAttribute("href").startsWith("#")) continue;
        const url = new URL(link.href);
        if (url.origin !== pageURL.origin || !localizedPages.includes(url.pathname)) continue;
        url.searchParams.set("lang", code);
        link.href = url.href;
      }
    }
    window.HiMarkdownI18n = { currentDictionary: dictionary, currentLanguage: code };
    document.dispatchEvent(new CustomEvent("himarkdown:langchange", { detail: { code } }));
  }

  const error = switcher.querySelector("[role=status]");
  async function choose(code, fromPicker) {
    const request = ++selection;
    error.hidden = true;
    select.value = code;
    try {
      if (!dictionaries.has(code)) {
        const response = await fetch(new URL(code + ".json", dictionaryBase));
        if (!response.ok) throw new Error("Language unavailable");
        dictionaries.set(code, await response.json());
      }
    } catch {
      if (request === selection) {
        select.value = current;
        error.hidden = false;
      }
      return;
    }
    if (request !== selection) return;
    if (fromPicker) {
      try { localStorage.setItem(storageKey, code); } catch { /* storage is optional */ }
      const url = new URL(location.href);
      url.searchParams.set("lang", code);
      history.replaceState(history.state, "", url);
    }
    apply(code, fromPicker || code !== "en" || pageURL.searchParams.has("lang") || Boolean(storedLanguage()));
  }

  const onlineOrigin = location.protocol === "https:" || location.protocol === "http:";
  if (onlineOrigin) {
    select.addEventListener("change", () => choose(select.value, true));
    switcher.hidden = false;
  }
  const initial = onlineOrigin ? resolveLanguage() : "en";
  apply("en", initial === "en" && (pageURL.searchParams.has("lang") || Boolean(storedLanguage())));
  if (initial !== "en") choose(initial, false);
})();
