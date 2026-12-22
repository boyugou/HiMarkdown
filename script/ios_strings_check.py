#!/usr/bin/env python3
"""Checks that every string the iPhone and iPad app looks up has a Simplified Chinese translation.

English falls back to the key itself. Other languages are translated before a release.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TABLE = ROOT / "Apps/iOS/Resources/zh-Hans.lproj/Localizable.strings"
LOOKUP = re.compile(r'(?:\bNSLocalizedString|\bL)\(\s*"((?:[^"\\]|\\.)*)"')


def key(literal: str) -> str:
    text = re.sub(r"\\u\{([0-9A-Fa-f]+)\}", lambda match: chr(int(match.group(1), 16)), literal)
    return text.replace('\\"', '"').replace("\\n", "\n")


table = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(TABLE)]))
missing = {}
for source in sorted((ROOT / "Apps/iOS").rglob("*.swift")):
    for match in LOOKUP.finditer(source.read_text(encoding="utf-8")):
        if not table.get(key(match.group(1))):
            missing.setdefault(key(match.group(1)), source.relative_to(ROOT))
for text, source in missing.items():
    print(f"{source}: no Simplified Chinese translation for {text!r}")
sys.exit(1 if missing else 0)
