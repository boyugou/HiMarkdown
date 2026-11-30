#!/usr/bin/env bash
# SwiftPM stages the Mac app outside Xcode, so compile the Icon Composer
# document explicitly. The packaging scripts also install the full legacy ICNS.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
metadata="$(mktemp -d)"
trap 'rm -rf "$metadata"' EXIT
xcrun actool --compile "$1" --platform macosx --minimum-deployment-target 15.0 \
  --target-device mac --app-icon HiMarkdownIcon \
  --output-partial-info-plist "$metadata/icon.plist" "$root/Packaging/HiMarkdownIcon.icon"
