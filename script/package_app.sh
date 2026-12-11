#!/usr/bin/env bash
#
# Build a distributable, Developer-ID-signed Hi Markdown.app and wrap it in a
# DMG that can be sent to other people. This is the release/distribution
# pipeline — distinct from script/build_and_run.sh, which stages an unsigned
# debug bundle for local testing.
#
# Stages:
#   1. Release build (swift build -c release).
#   2. Assemble the .app bundle, including the SwiftPM resource bundle that
#      carries the MathJax renderer (omitting it breaks math rendering).
#   3. Code sign inside-out with a Developer ID Application identity, the
#      hardened runtime, and the Developer ID entitlements.
#   4. Verify the signature and run a Gatekeeper assessment.
#   5. Build a DMG containing the app plus an /Applications drop target, and
#      sign the DMG.
#   6. Notarize and staple the app before copying it into the disk image, then
#      notarize and staple the signed DMG. Local packaging can opt out explicitly.
#
# Environment overrides:
#   DIST_DIR         Packaging output directory (default: dist).
#   SIGN_IDENTITY    Signing identity (default: the Developer ID Application
#                    identity found in the keychain).
#   NOTARY_PROFILE   notarytool keychain profile for distribution builds.
#   HIMARKDOWN_BUILD_COMMIT  Source commit to record inside the signed bundle.
#
# Output: dist/Hi Markdown.app and dist/Hi-Markdown-<version>.dmg

set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: ./script/package_app.sh [--check-bundle | --stage-app-store | --no-notarize]

Builds a release Hi Markdown.app bundle, signs it with Developer ID, and wraps
it in a signed, notarized DMG using the NOTARY_PROFILE keychain profile.

Options:
  --check-bundle  Build and stage the release .app, then verify required bundle
                  resources and metadata without signing or creating a DMG.
  --stage-app-store  Stage the Apple silicon app and extensions for store signing.
  --no-notarize     Build a local-only signed DMG without contacting Apple.
  -h, --help      Show this help
USAGE
}

STAGE_APP_STORE=0
CHECK_BUNDLE_ONLY=0
NOTARIZE=1
for arg in "$@"; do
  case "$arg" in
    --check-bundle)
      CHECK_BUNDLE_ONLY=1
      ;;
    --stage-app-store)
      STAGE_APP_STORE=1
      ;;
    --no-notarize)
      NOTARIZE=0
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      usage >&2
      exit 64
      ;;
  esac
done

if (( STAGE_APP_STORE + CHECK_BUNDLE_ONLY + 1 - NOTARIZE > 1 )); then
  echo "Choose one of --check-bundle, --stage-app-store, or --no-notarize." >&2
  exit 64
fi
if (( NOTARIZE && !STAGE_APP_STORE && !CHECK_BUNDLE_ONLY )); then
  : "${NOTARY_PROFILE:?Set NOTARY_PROFILE for distribution, or use --no-notarize for a local DMG}"
fi
if [[ -n "${HIMARKDOWN_BUILD_COMMIT:-}" && ! "$HIMARKDOWN_BUILD_COMMIT" =~ ^[0-9a-f]{40}$ ]]; then
  echo "HIMARKDOWN_BUILD_COMMIT must be a full Git commit SHA." >&2
  exit 64
fi

APP_NAME="HiMarkdown"
DISPLAY_NAME="Hi Markdown"
BUNDLE_ID="com.boyugou.himarkdown"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${DIST_DIR:-$ROOT_DIR/dist}"
APP_BUNDLE="$DIST_DIR/$DISPLAY_NAME.app"
EXECUTABLE_PATH="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
PACKAGING_DIR="$ROOT_DIR/Packaging"
ENTITLEMENTS="$PACKAGING_DIR/HiMarkdown-DeveloperID.entitlements"
if [[ "$STAGE_APP_STORE" -eq 1 ]]; then
  ENTITLEMENTS="$PACKAGING_DIR/HiMarkdown.entitlements"
fi

# Progress goes to stderr so that command substitution capturing a function's
# stdout (e.g. the DMG path from build_dmg) does not absorb log lines.
log() { printf '\n==> %s\n' "$1" >&2; }

check_file_exists() {
  local path="$1"
  if [[ ! -f "$path" ]]; then
    echo "Missing required bundle file: $path" >&2
    exit 1
  fi
}

check_arm64_binary() {
  local archs
  archs="$(/usr/bin/lipo -archs "$1")"
  if [[ "$archs" != arm64 ]]; then
    echo "Expected arm64 in $1, found $archs" >&2
    exit 1
  fi
}

check_plist_value() {
  local plist_path="$1"
  local key="$2"
  local expected="$3"
  local actual
  actual="$(/usr/libexec/PlistBuddy -c "Print :$key" "$plist_path")"
  if [[ "$actual" != "$expected" ]]; then
    echo "Unexpected $key in $plist_path: expected '$expected', got '$actual'" >&2
    exit 1
  fi
}

resolve_identity() {
  if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    printf '%s' "$SIGN_IDENTITY"
    return
  fi
  # First Developer ID Application identity in the keychain, resolved to its
  # SHA-1 hash so duplicate certificates with the same display name (which would
  # make codesign report an ambiguous match) are disambiguated.
  security find-identity -v -p codesigning |
    awk '/Developer ID Application/ && !found { print $2; found = 1 }'
}

app_version() {
  /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PACKAGING_DIR/Info.plist"
}

build_release() {
  log "Building release binary"
  /usr/bin/swift build --package-path "$ROOT_DIR" -c release --product "$APP_NAME" --arch arm64 -j "${BUILD_JOBS:-4}"
}

stage_bundle() {
  log "Assembling $DISPLAY_NAME.app"
  local bin_dir
  bin_dir="$(/usr/bin/swift build --package-path "$ROOT_DIR" -c release --arch arm64 --show-bin-path)"

  /bin/rm -rf "$APP_BUNDLE"
  /bin/mkdir -p "$APP_BUNDLE/Contents/MacOS"
  /bin/mkdir -p "$APP_BUNDLE/Contents/Resources"

  /bin/cp "$bin_dir/$APP_NAME" "$EXECUTABLE_PATH"
  /bin/cp "$PACKAGING_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
  if [[ -n "${HIMARKDOWN_BUILD_COMMIT:-}" ]]; then
    /usr/bin/plutil -insert HiMarkdownBuildCommit -string "$HIMARKDOWN_BUILD_COMMIT" "$APP_BUNDLE/Contents/Info.plist"
  fi
  "$ROOT_DIR/script/compile_app_icon.sh" "$APP_BUNDLE/Contents/Resources"
  /bin/cp "$PACKAGING_DIR/HiMarkdownIcon.icns" "$APP_BUNDLE/Contents/Resources/HiMarkdownIcon.icns"
  /bin/cp "$PACKAGING_DIR/PrivacyInfo.xcprivacy" "$APP_BUNDLE/Contents/Resources/PrivacyInfo.xcprivacy"
  # Keep a copy of the entitlements inside the bundle for inspection parity with
  # the App Store staging script. The signature, not this file, is what binds
  # the entitlements to the app.
  /bin/cp "$ENTITLEMENTS" "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements"

  # A shared SwiftPM products directory can also contain test fixtures.
  # Ship the modules that supply the app's resources.
  local bundle
  for bundle in "$bin_dir/${APP_NAME}_${APP_NAME}.bundle" "$bin_dir/${APP_NAME}_MarkdownRender.bundle"; do
    /bin/cp -R "$bundle" "$APP_BUNDLE/Contents/Resources/"
  done
  # Note: the bundles are standard macOS bundles (Contents/Info.plist plus
  # Contents/Resources) and arrive unsigned; sign_bundle signs them with the
  # release identity. The app loads them via SwiftPMResourceBundle (explicit
  # root probing), NOT SwiftPM's Bundle.module, which fatalErrors in a packaged
  # .app.

  # Mach-O metadata: stamp a creation marker so Finder shows the icon promptly.
  /usr/bin/touch "$APP_BUNDLE"
}

# Localization verification (find_lproj_dir, check_localizations) is shared with
# build_and_run.sh; the single definition lives in script/lib so the two staging
# scripts can't drift. It resolves APP_NAME/APP_BUNDLE/check_file_exists (defined
# above) at call time.
source "$ROOT_DIR/script/lib/localization_checks.sh"

# Quick Look extension build/embed/sign helpers, shared with build_and_run.sh
# and verify_quicklook.sh.
source "$ROOT_DIR/script/lib/quicklook.sh"

check_bundle() {
  check_file_exists "$APP_BUNDLE/Contents/Info.plist"
  check_file_exists "$EXECUTABLE_PATH"
  check_arm64_binary "$EXECUTABLE_PATH"
  check_file_exists "$APP_BUNDLE/Contents/Resources/Assets.car"
  check_file_exists "$APP_BUNDLE/Contents/Resources/HiMarkdownIcon.icns"
  check_file_exists "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements"
  check_file_exists "$APP_BUNDLE/Contents/Resources/PrivacyInfo.xcprivacy"
  check_renderer_resources
  /usr/bin/plutil -lint "$APP_BUNDLE/Contents/Info.plist" >/dev/null
  /usr/bin/plutil -lint "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements" >/dev/null
  /usr/bin/plutil -lint "$APP_BUNDLE/Contents/Resources/PrivacyInfo.xcprivacy" >/dev/null
  check_plist_value "$APP_BUNDLE/Contents/Info.plist" "CFBundleExecutable" "$APP_NAME"
  check_plist_value "$APP_BUNDLE/Contents/Info.plist" "CFBundlePackageType" "APPL"
  check_plist_value "$APP_BUNDLE/Contents/Info.plist" "LSMinimumSystemVersion" "15.0"
  check_plist_value "$APP_BUNDLE/Contents/Info.plist" "LSApplicationCategoryType" "public.app-category.productivity"
  check_plist_value "$APP_BUNDLE/Contents/Info.plist" "UTImportedTypeDeclarations:0:UTTypeIdentifier" "net.daringfireball.markdown"
  check_plist_value "$APP_BUNDLE/Contents/Info.plist" "UTImportedTypeDeclarations:0:UTTypeConformsTo:0" "public.plain-text"
  check_plist_value "$APP_BUNDLE/Contents/Info.plist" "UTImportedTypeDeclarations:0:UTTypeTagSpecification:public\\.mime-type" "text/markdown"
  check_plist_value "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements" "com.apple.security.app-sandbox" "true"
  check_plist_value "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements" "com.apple.security.print" "true"
  check_plist_value "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements" "com.apple.security.files.user-selected.read-write" "true"
  check_plist_value "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements" "com.apple.security.files.bookmarks.app-scope" "true"
  if [[ "$STAGE_APP_STORE" -eq 0 ]]; then
    check_plist_value "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements" "com.apple.security.cs.allow-jit" "true"
  fi
  check_localizations
}

embed_quicklook() {
  log "Building and embedding the Quick Look extensions"
  local products
  products="$(quicklook_build Release "$DIST_DIR/quicklook-dd")"
  quicklook_embed "$APP_BUNDLE" "$products"
  local ext
  for ext in "${QL_EXTENSIONS[@]}"; do
    check_arm64_binary "$APP_BUNDLE/Contents/PlugIns/$ext.appex/Contents/MacOS/$ext"
  done
}

sign_bundle() {
  local identity="$1"
  log "Signing with: $identity"

  # Sign nested code inside-out: the Quick Look extensions first, then the
  # executable, then the app bundle (whose signature seals the now-signed
  # PlugIns). The preview extension takes the JIT-bearing entitlements its
  # bundled JavaScriptCore (MathJax) needs under the hardened runtime.
  if [[ -d "$APP_BUNDLE/Contents/PlugIns" ]]; then
    quicklook_sign_extensions "$APP_BUNDLE" "$identity" hardened
  fi

  # The SwiftPM resource bundles are standard bundles (they carry an Info.plist)
  # and arrive unsigned. Sign each inside-out with the release identity so the
  # app never seals unsigned nested bundles, which notarization and App Store
  # validation both inspect.
  local resource_bundle
  for resource_bundle in "$APP_BUNDLE"/Contents/Resources/*.bundle; do
    [[ -d "$resource_bundle" ]] || continue
    /usr/bin/codesign --force --timestamp --sign "$identity" "$resource_bundle"
  done

  /usr/bin/codesign --force --timestamp --options runtime \
    --entitlements "$ENTITLEMENTS" \
    --sign "$identity" "$EXECUTABLE_PATH"

  /usr/bin/codesign --force --timestamp --options runtime \
    --entitlements "$ENTITLEMENTS" \
    --sign "$identity" "$APP_BUNDLE"
}

verify_bundle() {
  log "Verifying signature"
  /usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
  /usr/bin/codesign --display --entitlements :- "$APP_BUNDLE" >/dev/null
  log "Gatekeeper assessment"
  # Pre-notarization this reports "rejected"; that is expected until the DMG is
  # notarized. Do not fail the build on it.
  /usr/sbin/spctl --assess --type execute --verbose=4 "$APP_BUNDLE" || true
}

build_dmg() {
  local identity="$1"
  local version
  version="$(app_version)"
  local dmg_path="$DIST_DIR/Hi-Markdown-${version}.dmg"
  local staging="$DIST_DIR/dmg-staging"

  log "Building DMG: $(basename "$dmg_path")"
  /bin/rm -rf "$staging" "$dmg_path" || return 1
  /bin/mkdir -p "$staging" || return 1
  /usr/bin/ditto "$APP_BUNDLE" "$staging/$DISPLAY_NAME.app" || return 1
  /bin/ln -s /Applications "$staging/Applications" || return 1

  /usr/bin/hdiutil create \
    -volname "$DISPLAY_NAME" \
    -srcfolder "$staging" \
    -ov -format UDZO \
    "$dmg_path" >/dev/null || return 1
  /bin/rm -rf "$staging"

  /usr/bin/codesign --force --timestamp --sign "$identity" "$dmg_path" || return 1
  printf '%s' "$dmg_path"
}

notarize() {
  local artifact="$1" receipt="$2"
  log "Submitting $(basename "$artifact") for notarization"
  /usr/bin/xcrun notarytool submit "$artifact" \
    --keychain-profile "$NOTARY_PROFILE" --wait --output-format json > "$receipt"
  /bin/cat "$receipt" >&2
  [[ "$(/usr/bin/plutil -extract status raw -o - "$receipt")" == "Accepted" ]] || {
    echo "Apple did not accept $(basename "$artifact")." >&2
    return 1
  }
}

main() {
  local identity
  if (( !STAGE_APP_STORE && !CHECK_BUNDLE_ONLY )); then
    identity="$(resolve_identity)"
    [[ -n "$identity" ]] || { echo "Set SIGN_IDENTITY or install a Developer ID Application certificate." >&2; exit 1; }
  fi
  build_release
  stage_bundle
  check_bundle

  if [[ "$STAGE_APP_STORE" -eq 1 ]]; then
    /usr/bin/plutil -replace ITSAppUsesNonExemptEncryption -bool NO "$APP_BUNDLE/Contents/Info.plist"
    embed_quicklook
    log "Staged for App Store signing: $APP_BUNDLE"
    return
  fi
  if [[ "$CHECK_BUNDLE_ONLY" -eq 1 ]]; then
    log "Release bundle check passed."
    echo "App: $APP_BUNDLE"
    return
  fi

  embed_quicklook
  sign_bundle "$identity"
  verify_bundle
  if (( NOTARIZE )); then
    local archive="$DIST_DIR/$APP_NAME-notary.zip"
    /usr/bin/ditto -c -k --keepParent "$APP_BUNDLE" "$archive"
    notarize "$archive" "$DIST_DIR/app-notarization.json"
    /bin/rm -f "$archive"
    /usr/bin/xcrun stapler staple "$APP_BUNDLE"
    /usr/bin/xcrun stapler validate "$APP_BUNDLE"
    /usr/sbin/spctl --assess --type execute --verbose=4 "$APP_BUNDLE"
  fi
  local dmg_path
  dmg_path="$(build_dmg "$identity")"

  if (( NOTARIZE )); then
    notarize "$dmg_path" "$DIST_DIR/dmg-notarization.json"
    /usr/bin/xcrun stapler staple "$dmg_path"
    /usr/bin/xcrun stapler validate "$dmg_path"
    /usr/sbin/spctl --assess --type open --context context:primary-signature --verbose=4 "$dmg_path"
  else
    log "Created a local-only DMG (--no-notarize)"
  fi

  log "Done"
  echo "App: $APP_BUNDLE"
  echo "DMG: $dmg_path"
}

main "$@"
