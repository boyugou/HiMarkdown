#!/usr/bin/env python3
"""Checks that every string the iPhone and iPad app and its share extension look up is translated.

Every commit needs Simplified Chinese; English falls back to the key itself. The other languages
are translated once, before a release: `--every-language` checks them all.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Apps/iOS/Resources"
LOOKUP = re.compile(r'(?:\bNSLocalizedString|\bL)\(\s*"((?:[^"\\]|\\.)*)"')
PLACEHOLDER = re.compile(r"%(?:\d+\$)?[@d]")


def key(literal: str) -> str:
    text = re.sub(r"\\u\{([0-9A-Fa-f]+)\}", lambda match: chr(int(match.group(1), 16)), literal)
    return text.replace('\\"', '"').replace("\\n", "\n")


def table(language: str) -> dict:
    path = RESOURCES / f"{language}.lproj/Localizable.strings"
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)]))


used = {}
for folder in ("Apps/iOS", "Apps/ShareExtension"):
    for source in sorted((ROOT / folder).rglob("*.swift")):
        for match in LOOKUP.finditer(source.read_text(encoding="utf-8")):
            used.setdefault(key(match.group(1)), source.relative_to(ROOT))

if "--every-language" in sys.argv[1:]:
    languages = sorted(path.name.removesuffix(".lproj") for path in RESOURCES.glob("*.lproj"))
    languages.remove("en")
else:
    languages = ["zh-Hans"]

failed = False
for language in languages:
    if not (RESOURCES / f"{language}.lproj/Welcome.markdown").exists():
        print(f"no {language} welcome document")
        failed = True
    translations = table(language)
    for text, source in used.items():
        translation = translations.get(text)
        if not translation:
            print(f"{source}: no {language} translation for {text!r}")
        elif sorted(PLACEHOLDER.findall(translation)) != sorted(PLACEHOLDER.findall(text)):
            print(f"{source}: the {language} translation of {text!r} has other placeholders: {translation!r}")
        else:
            continue
        failed = True
sys.exit(1 if failed else 0)
