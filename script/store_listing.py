#!/usr/bin/env python3
"""The App Store listing of Hi Markdown in every language, read from Packaging/Listing.

  python3 script/store_listing.py                     # checks the files that exist
  python3 script/store_listing.py --every-language    # also needs every language, up to date
  python3 script/store_listing.py --stamp LANGUAGE... # marks a translation as up to date

English is the source. Every commit needs Simplified Chinese; the other languages are translated
once, before a release. `translates` names the English text a translation was made from.
"""

import hashlib
import json
import re
import sys
from pathlib import Path

FOLDER = Path(__file__).resolve().parent.parent / "Packaging/Listing"
SOURCE = "en-US"
# The App Store offers no Persian, Filipino or Swahili listing.
LANGUAGES = (
    "ar-SA bn-BD ca cs da de-DE el es-ES fi fr-FR gu-IN he hi hu id it ja ko ml-IN mr-IN ms nl-NL no "
    "pa-IN pl pt-BR ro ru sv ta-IN te-IN th tr uk ur-PK vi zh-Hans zh-Hant"
).split()
# These listings show the text of another one.
SHARED = {"es-MX": "es-ES", "fr-CA": "fr-FR"}
LIMITS = {
    "subtitle": 30,
    "keywords": 100,
    "promotionalText": 170,
    "description.ios": 4000,
    "description.macos": 4000,
    "whatsNew.ios": 4000,
    "whatsNew.macos": 4000,
}
UNCHANGED = ("LaTeX", "Mermaid", "PDF", "HTML", "EPUB", "Word", "---")


def path(language: str) -> Path:
    return FOLDER / f"{language}.json"


def read(language: str) -> dict:
    return json.loads(path(language).read_text(encoding="utf-8"))


def version_of_source() -> str:
    return hashlib.sha256(path(SOURCE).read_bytes()).hexdigest()[:12]


def fields(listing: dict) -> dict[str, str]:
    flat = {}
    for name, value in listing.items():
        if name != "translates":
            flat |= {f"{name}.{key}": text for key, text in value.items()} if isinstance(value, dict) else {name: value}
    return flat


def bullets(text: str) -> int:
    return sum(line.startswith("- ") for line in text.split("\n"))


def problems(language: str) -> list[str]:
    source, listing = fields(read(SOURCE)), fields(read(language))
    if set(listing) != set(LIMITS):
        return [f"{language}: the fields are {sorted(listing)}, not {sorted(LIMITS)}"]
    found = []
    for name, limit in LIMITS.items():
        text, original = listing[name], source[name]
        if not text.strip() or text != text.strip():
            found.append(f"{name}: empty, or a space at the edge")
        if len(text) > limit:
            found.append(f"{name}: {len(text)} characters, {limit} allowed")
        if name == "keywords":
            words = text.split(",")
            if any(word != word.strip() or not word for word in words) or len(set(words)) != len(words):
                found.append("keywords: separate them with a comma only, and use each one once")
            continue
        if bullets(text) != bullets(original) or text.count("\n\n") != original.count("\n\n"):
            found.append(f"{name}: the lists or paragraphs differ from the English ones")
        named = [word for word in UNCHANGED if re.search(rf"(?<!\w){re.escape(word)}(?!\w)", original)]
        found += [f"{name}: keep {word!r}" for word in named if word not in text]
        if name.startswith("description") and "Hi Markdown" not in text:
            found.append(f"{name}: keep the product name")
        if language != SOURCE and text == original:
            found.append(f"{name}: not translated")
    return [f"{language}: {problem}" for problem in found]


def every_listing() -> dict[str, dict]:
    """The text for each App Store locale. Ends the script if a language is missing or out of date."""
    found = check(every_language=True)
    if found:
        sys.exit("\n".join(found))
    listings = {language: read(language) for language in (SOURCE, *LANGUAGES)}
    return listings | {locale: listings[language] for locale, language in SHARED.items()}


def check(every_language: bool) -> list[str]:
    existing = {file.stem for file in FOLDER.glob("*.json")}
    found = [f"{name}: not a language of the listing" for name in sorted(existing - {SOURCE, *LANGUAGES})]
    for language in (SOURCE, *LANGUAGES):
        if language not in existing:
            if every_language or language in (SOURCE, "zh-Hans"):
                found.append(f"{language}: missing")
            continue
        up_to_date = language == SOURCE or read(language).get("translates") == version_of_source()
        if up_to_date:
            found += problems(language)
        elif every_language or language == "zh-Hans":
            found.append(f"{language}: translates an older English text")
    return found


def main() -> None:
    match sys.argv[1:]:
        case ["--stamp", *languages] if languages:
            for language in languages:
                listing = {"translates": version_of_source()} | {k: v for k, v in read(language).items() if k != "translates"}
                path(language).write_text(json.dumps(listing, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            found = [problem for language in languages for problem in problems(language)]
        case [] | ["--every-language"]:
            found = check(every_language=len(sys.argv) > 1)
        case _:
            sys.exit(__doc__)
    if found:
        sys.exit("\n".join(found))


if __name__ == "__main__":
    main()
