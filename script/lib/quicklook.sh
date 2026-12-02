# Shared helpers for building, embedding, and signing the two macOS Quick Look
# app extensions (preview + thumbnail). Sourced by build_and_run.sh (debug,
# ad-hoc), package_app.sh (release, Developer ID), and verify_quicklook.sh.
#
# The extensions live in a standalone xcodegen project (Apps/QuickLook) that is
# separate from the macOS app's own `swift build` pipeline. In a Release build
# xcodebuild links the SwiftPM products statically into each .appex, so the
# bundles are self-contained (no embedded frameworks) and drop into the
# swift-build-staged app under Contents/PlugIns without any framework wiring.
#
# The caller must set ROOT_DIR before sourcing.

QL_SPEC="$ROOT_DIR/Apps/QuickLook/project.yml"
QL_PROJECT="$ROOT_DIR/Apps/QuickLook/HiMarkdownQuickLook.xcodeproj"
QL_SCHEME="HiMarkdownQuickLook"

# Names of the two extension bundles (without the .appex suffix).
QL_EXTENSIONS=(QuickLookPreview QuickLookThumbnail)

# Both extensions are sandboxed. The preview additionally pre-renders math
# through the bundled MathJax renderer, which runs in JavaScriptCore; under the
# hardened runtime (Developer ID) that needs JIT-capable memory, so its hardened
# signature adds `com.apple.security.cs.allow-jit`. The thumbnail is plain Core
# Graphics and never needs it. The entitlements are written to a temp plist at
# sign time rather than committed as standalone files.
# $1 = "preview"|"thumbnail", $2 = "hardened"|"plain". Echoes the temp path.
_quicklook_write_entitlements() {
  local kind="$1" mode="$2" file
  file="$(/usr/bin/mktemp -t himarkdown-quicklook-entitlements)"
  {
    printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>'
    printf '%s\n' '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
    printf '%s\n' '<plist version="1.0"><dict>'
    printf '%s\n' '  <key>com.apple.security.app-sandbox</key><true/>'
    if [[ "$kind" == "preview" && "$mode" == "hardened" ]]; then
      printf '%s\n' '  <key>com.apple.security.cs.allow-jit</key><true/>'
    fi
    printf '%s\n' '</dict></plist>'
  } >"$file"
  printf '%s' "$file"
}

# Build both .appex bundles. $1 = configuration (Debug|Release),
# $2 = derivedDataPath. Echoes the products directory on stdout; all build
# chatter goes to stderr so the caller can capture just the path.
quicklook_build() {
  local config="$1" derived_data="$2"
  if ! command -v xcodegen >/dev/null; then
    echo "xcodegen is required to build the Quick Look extensions (brew install xcodegen)" >&2
    return 1
  fi
  xcodegen generate --spec "$QL_SPEC" >&2 || return 1
  # Set ARCHS on the invocation so it also applies to Swift package dependencies.
  /usr/bin/xcodebuild -project "$QL_PROJECT" -scheme "$QL_SCHEME" \
    -jobs "${BUILD_JOBS:-4}" -configuration "$config" -destination 'generic/platform=macOS' \
    -derivedDataPath "$derived_data" ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build >&2 || return 1
  printf '%s' "$derived_data/Build/Products/$config"
}

# Copy the built .appex bundles into the app's Contents/PlugIns.
# $1 = app bundle path, $2 = products directory (from quicklook_build).
quicklook_embed() {
  local app_bundle="$1" products="$2"
  local plugins="$app_bundle/Contents/PlugIns"
  /bin/mkdir -p "$plugins"
  local ext
  for ext in "${QL_EXTENSIONS[@]}"; do
    if [[ ! -d "$products/$ext.appex" ]]; then
      echo "Missing built extension: $products/$ext.appex" >&2
      return 1
    fi
    /bin/rm -rf "$plugins/$ext.appex"
    /bin/cp -R "$products/$ext.appex" "$plugins/"
  done
}

# Sign the embedded extensions in place. Nested code must be signed before the
# outer app (inside-out), so the caller signs the app afterwards.
# $1 = app bundle path, $2 = signing identity ("-" for ad-hoc),
# $3 = "hardened" to add --timestamp --options runtime (Developer ID), any other
# value for a plain (ad-hoc/local) signature.
quicklook_sign_extensions() {
  local app_bundle="$1" identity="$2" mode="${3:-plain}"
  local plugins="$app_bundle/Contents/PlugIns"
  local hardened_flags=()
  if [[ "$mode" == "hardened" ]]; then
    hardened_flags=(--timestamp --options runtime)
  fi
  local preview_ent thumbnail_ent
  preview_ent="$(_quicklook_write_entitlements preview "$mode")"
  thumbnail_ent="$(_quicklook_write_entitlements thumbnail "$mode")"
  # ${arr[@]+"${arr[@]}"} expands safely to nothing when the array is empty
  # (plain mode) under `set -u` on the macOS system bash.
  /usr/bin/codesign --force --sign "$identity" ${hardened_flags[@]+"${hardened_flags[@]}"} \
    --entitlements "$preview_ent" "$plugins/QuickLookPreview.appex"
  /usr/bin/codesign --force --sign "$identity" ${hardened_flags[@]+"${hardened_flags[@]}"} \
    --entitlements "$thumbnail_ent" "$plugins/QuickLookThumbnail.appex"
  /bin/rm -f "$preview_ent" "$thumbnail_ent"
}
