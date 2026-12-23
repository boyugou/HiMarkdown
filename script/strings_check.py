#!/usr/bin/env python3
"""Checks that the strings of both apps and of the share extension are translated.

Every commit needs Simplified Chinese; English falls back to the key itself. The other languages
are translated once, before a release: `--every-language` checks them all, and nothing is
published or submitted before it passes.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAC = ROOT / "Sources/HiMarkdown/Resources"
PHONE = ROOT / "Apps/iOS/Resources"
LOOKUP = re.compile(r'(?:\bNSLocalizedString|\bL)\(\s*"((?:[^"\\]|\\.)*)"')
# A translation can number the placeholders to change their order.
PLACEHOLDER = re.compile(r"%(?:\d+\$)?([@d])")


def key(literal: str) -> str:
    text = re.sub(r"\\u\{([0-9A-Fa-f]+)\}", lambda match: chr(int(match.group(1), 16)), literal)
    return text.replace('\\"', '"').replace("\\n", "\n")


def table(resources: Path, language: str) -> dict[str, str]:
    path = resources / f"{language}.lproj/Localizable.strings"
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)]))


def translated_languages(resources: Path) -> list[str]:
    return sorted({path.name.removesuffix(".lproj") for path in resources.glob("*.lproj")} - {"en"})


def phone_strings() -> dict[str, str]:
    """Every string the iPhone and iPad app and its share extension look up, and the file that does."""
    used = {}
    for folder in ("Apps/iOS", "Apps/ShareExtension"):
        for source in sorted((ROOT / folder).rglob("*.swift")):
            for match in LOOKUP.finditer(source.read_text(encoding="utf-8")):
                used.setdefault(key(match.group(1)), str(source.relative_to(ROOT)))
    return used


def problems(resources: Path, language: str, used: dict[str, str]) -> list[str]:
    found = []
    translations = table(resources, language)
    for text, source in used.items():
        translation = translations.get(text)
        if not translation:
            found.append(f"{source}: no {language} translation for {text!r}")
        elif sorted(PLACEHOLDER.findall(translation)) != sorted(PLACEHOLDER.findall(text)):
            found.append(f"{source}: the {language} translation of {text!r} has other placeholders: {translation!r}")
    return found


def check(every_language: bool) -> list[str]:
    found = []
    used = phone_strings()
    for language in translated_languages(PHONE) if every_language else ["zh-Hans"]:
        if not (PHONE / f"{language}.lproj/Welcome.markdown").exists():
            found.append(f"no {language} welcome document")
        found += problems(PHONE, language, used)
    if every_language:
        # LocalizationTests compare the Chinese strings of the Mac app with its code.
        used = dict.fromkeys(table(MAC, "zh-Hans"), str(MAC.relative_to(ROOT)))
        for language in translated_languages(MAC):
            found += problems(MAC, language, used)
    return found


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["--every-language"]):
        sys.exit(__doc__)
    if result := check(every_language=len(sys.argv) > 1):
        sys.exit("\n".join(result))
