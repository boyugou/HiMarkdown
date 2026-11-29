#!/bin/bash
# Verification for the macOS Quick Look preview + thumbnail extensions.
#
# Two layers, mirroring script/verify_macos_export.sh's split between what the
# headless build can prove and what needs the live system:
#
#   1. Build + structure (always, hard-asserted): both .appex build via
#      xcodebuild, are universal (arm64 + x86_64), link no non-system dynamic
#      frameworks (the SwiftPM products are statically linked, so each bundle is
#      self-contained and drops into the swift-build-staged app), and carry the
#      correct Quick Look Info.plist wiring.
#
#   2. Live registration + qlmanage (best-effort, reported not asserted): needs a
#      real Team-ID signature — pkd rejects ad-hoc-signed extensions — so this
#      layer runs only when a Developer ID identity is available. It signs the
#      extensions into a copy of the staged app under ~/Applications (a
#      pkd-scanned location), registers it, reports whether pkd picks up each
#      extension, and drives qlmanage, then unregisters and removes the copy.
#      Note: `qlmanage -p` cannot exercise data-based QLPreviewProvider HTML
#      previews (a limitation of that legacy tool); the preview's HTML output is
#      covered by QuickLookPreviewHTMLTests instead.
#
# Usage: ./script/verify_quicklook.sh [sample.md]
set -uo pipefail

cd "$(dirname "$0")/.."
ROOT_DIR="$PWD"
SAMPLE="${1:-$ROOT_DIR/Samples/showcase.md}"
source "$ROOT_DIR/script/lib/quicklook.sh"

DERIVED_DATA="$ROOT_DIR/dist/quicklook-verify-dd"
status=0

# --- Layer 1: build + structure -------------------------------------------

echo "Building the Quick Look extensions (Release)..."
PRODUCTS="$(quicklook_build Release "$DERIVED_DATA")" || { echo "FAIL: extensions did not build" >&2; exit 1; }

check_appex () {
  # $1 = extension name, $2 = expected extension-point id
  local name="$1" point="$2"
  local appex="$PRODUCTS/$name.appex"
  local bin="$appex/Contents/MacOS/$name"
  local plist="$appex/Contents/Info.plist"
  local ok=1

  [ -d "$appex" ] || { echo "  $name: bundle missing"; return 1; }
  # Universal binary.
  local archs; archs="$(/usr/bin/lipo -archs "$bin" 2>/dev/null)"
  [[ "$archs" == *arm64* && "$archs" == *x86_64* ]] || { echo "  $name: not universal (archs=$archs)"; ok=0; }
  # Self-contained: no non-system @rpath framework dependencies.
  local rpath_frameworks; rpath_frameworks="$(/usr/bin/otool -L "$bin" | /usr/bin/grep -E '@rpath/.*\.framework' || true)"
  [ -z "$rpath_frameworks" ] || { echo "  $name: has non-system framework deps:"; echo "$rpath_frameworks"; ok=0; }
  # Correct Quick Look wiring.
  local got_point; got_point="$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "$plist" 2>/dev/null)"
  [ "$got_point" = "$point" ] || { echo "  $name: extension point '$got_point' != '$point'"; ok=0; }
  local got_type; got_type="$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionAttributes:QLSupportedContentTypes:0' "$plist" 2>/dev/null)"
  [ "$got_type" = "net.daringfireball.markdown" ] || { echo "  $name: supported type '$got_type' != markdown"; ok=0; }

  [ "$ok" -eq 1 ] && echo "  $name: universal, self-contained, $point"
  return $((1 - ok))
}

echo "Checking bundle structure..."
check_appex QuickLookPreview   com.apple.quicklook.preview   || status=1
check_appex QuickLookThumbnail com.apple.quicklook.thumbnail || status=1

if [ "$status" -ne 0 ]; then
  echo "FAIL: Quick Look extensions are not well-formed." >&2
  exit 1
fi
echo "PASS: both extensions build and are well-formed."

# --- Layer 2: live registration + qlmanage (best-effort) ------------------

resolve_identity () {
  if [ -n "${SIGN_IDENTITY:-}" ]; then printf '%s' "$SIGN_IDENTITY"; return; fi
  security find-identity -v -p codesigning 2>/dev/null \
    | grep "Developer ID Application" | head -n 1 \
    | sed -E 's/^[[:space:]]*[0-9]+\)[[:space:]]+([0-9A-F]+)[[:space:]]+".*"$/\1/'
}

IDENTITY="$(resolve_identity)"
if [ -z "$IDENTITY" ]; then
  echo
  echo "No Developer ID identity found: skipping the live Quick Look check."
  echo "(pkd rejects ad-hoc-signed extensions, so live registration needs a Team-ID signature.)"
  exit 0
fi

echo
echo "Developer ID found; running the live registration check..."
./script/build_and_run.sh --check-bundle >/dev/null 2>&1 || { echo "FAIL: could not stage the app" >&2; exit 1; }

LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
VERIFY_APP="$HOME/Applications/Hi Markdown (Quick Look verify).app"
PREVIEW_ID=com.boyugou.himarkdown.QuickLookPreview
THUMBNAIL_ID=com.boyugou.himarkdown.QuickLookThumbnail

cleanup () {
  "$LSREGISTER" -u "$VERIFY_APP" >/dev/null 2>&1 || true
  /usr/bin/pkill -x HiMarkdown >/dev/null 2>&1 || true
  /bin/rm -rf "$VERIFY_APP"
}
trap cleanup EXIT

/bin/mkdir -p "$HOME/Applications"
/bin/rm -rf "$VERIFY_APP"
/bin/cp -R "$ROOT_DIR/dist/Hi Markdown.app" "$VERIFY_APP"
quicklook_embed "$VERIFY_APP" "$PRODUCTS"
quicklook_sign_extensions "$VERIFY_APP" "$IDENTITY" hardened
# Sign the executable then the app (inside-out) so the outer signature seals the
# now-signed extensions.
/usr/bin/codesign --force --timestamp --options runtime --sign "$IDENTITY" \
  --entitlements "$ROOT_DIR/Packaging/HiMarkdown-DeveloperID.entitlements" \
  "$VERIFY_APP/Contents/MacOS/HiMarkdown" >/dev/null 2>&1
/usr/bin/codesign --force --timestamp --options runtime --sign "$IDENTITY" \
  --entitlements "$ROOT_DIR/Packaging/HiMarkdown-DeveloperID.entitlements" \
  "$VERIFY_APP" >/dev/null 2>&1

"$LSREGISTER" -f "$VERIFY_APP"
/usr/bin/open -gj "$VERIFY_APP" >/dev/null 2>&1 || true

wait_registered () {
  local id="$1" i=0
  while [ "$i" -lt 10 ]; do
    pluginkit -mv -i "$id" 2>/dev/null | grep -q "$id" && return 0
    sleep 2; i=$((i + 1))
  done
  return 1
}

if wait_registered "$PREVIEW_ID"; then echo "  preview extension: REGISTERED with pkd"; else echo "  preview extension: not registered"; fi
if wait_registered "$THUMBNAIL_ID"; then echo "  thumbnail extension: REGISTERED with pkd"; else echo "  thumbnail extension: not registered"; fi
/usr/bin/pkill -x HiMarkdown >/dev/null 2>&1 || true

qlmanage -r >/dev/null 2>&1 || true
qlmanage -r cache >/dev/null 2>&1 || true
OUT="$(/usr/bin/mktemp -d)"
echo "  qlmanage -t (thumbnail):"
qlmanage -x -t -s 512 -o "$OUT" "$SAMPLE" 2>&1 | grep -iE "produced|did not" | sed 's/^/    /'
echo "  qlmanage -p (preview; legacy tool cannot drive data-based HTML previews):"
qlmanage -x -p -o "$OUT" "$SAMPLE" 2>&1 | grep -iE "produced|did not" | sed 's/^/    /'
/bin/rm -rf "$OUT"

echo
echo "Live check complete (registration + qlmanage reported above)."
exit 0
