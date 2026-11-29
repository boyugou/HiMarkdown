#!/usr/bin/env bash
set -euo pipefail

APP_NAME="HiMarkdown"
DISPLAY_NAME="Hi Markdown"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
LOCK_DIR="$DIST_DIR/.build_and_run.lock"
APP_BUNDLE="$DIST_DIR/$DISPLAY_NAME.app"
EXECUTABLE_PATH="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
PACKAGING_DIR="$ROOT_DIR/Packaging"

MODE="${1:-}"

print_usage() {
  cat <<'USAGE'
Usage: ./script/build_and_run.sh [--check-bundle|--verify|--logs|--telemetry|--debug|--help]

Modes:
  --check-bundle  Build and stage the .app bundle, then verify required packaging files without launching.
  --verify        Build and stage the .app bundle, verify packaging files, launch, and check the process starts.
  --logs          Build, stage, launch, then stream unified logs for HiMarkdown.
  --telemetry     Alias for --logs.
  --debug         Build, stage, launch, then attach lldb to the running app process.
  --help, -h      Print this help without building or launching.

Environment:
  HIMARKDOWN_WITH_QUICKLOOK=1  Also build the macOS Quick Look extensions
                  (Apps/QuickLook), embed them under Contents/PlugIns, and
                  ad-hoc sign them. Off by default so the normal debug loop
                  stays fast. Ad-hoc-signed extensions are not registered by the
                  system (pkd needs a Team-ID signature) — use package_app.sh for
                  a Developer-ID build whose extensions the system will register.
USAGE
}

case "$MODE" in
  --help|-h)
    print_usage
    exit 0
    ;;
esac

release_run_lock() {
  /bin/rm -rf "$LOCK_DIR"
}

acquire_run_lock() {
  /bin/mkdir -p "$DIST_DIR"

  local waited=0
  while ! /bin/mkdir "$LOCK_DIR" 2>/dev/null; do
    if (( waited == 0 )); then
      echo "Another build/run operation is staging Hi Markdown; waiting for bundle lock..."
    fi
    /bin/sleep 1
    waited=$((waited + 1))
  done

  trap release_run_lock EXIT
}

stop_running_app() {
  local pid
  while IFS= read -r pid; do
    [[ -z "$pid" ]] || /bin/kill "$pid" 2>/dev/null || true
  done < <(running_staged_app)
}

build_app() {
  /usr/bin/swift build --package-path "$ROOT_DIR" -c debug
}

stage_bundle() {
  local bin_dir
  bin_dir="$(/usr/bin/swift build --package-path "$ROOT_DIR" -c debug --show-bin-path)"
  local binary_path="$bin_dir/$APP_NAME"
  local resource_bundle="$bin_dir/${APP_NAME}_${APP_NAME}.bundle"

  /bin/rm -rf "$APP_BUNDLE"
  # Recreate the bundle only while the script-level staging lock is held.
  /bin/mkdir -p "$APP_BUNDLE/Contents/MacOS"
  /bin/mkdir -p "$APP_BUNDLE/Contents/Resources"
  /bin/cp "$binary_path" "$EXECUTABLE_PATH"
  /bin/cp "$PACKAGING_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
  /bin/cp "$PACKAGING_DIR/HiMarkdownIcon.icns" "$APP_BUNDLE/Contents/Resources/HiMarkdownIcon.icns"
  /bin/cp "$PACKAGING_DIR/HiMarkdown.entitlements" "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements"
  /bin/cp "$PACKAGING_DIR/PrivacyInfo.xcprivacy" "$APP_BUNDLE/Contents/Resources/PrivacyInfo.xcprivacy"

  if [[ ! -d "$resource_bundle" ]]; then
    echo "Missing resource bundle: $resource_bundle" >&2
    exit 1
  fi
  # Stage every SwiftPM module resource bundle, not just the executable's own.
  # After the monorepo split, module resources live in per-target bundles
  # (e.g. HiMarkdown_MarkdownRender.bundle carries mathjax-svg.bundle.js, which
  # MarkdownRenderResource loads by that bundle name); copying only
  # HiMarkdown_HiMarkdown.bundle left MathJax math unrenderable in the staged app.
  for bundle in "$bin_dir"/*.bundle; do
    [[ -d "$bundle" ]] && /bin/cp -R "$bundle" "$APP_BUNDLE/Contents/Resources/"
  done
}

stage_quicklook_extensions() {
  # Release, not Debug: a Debug build produces a non-relocatable `.debug.dylib`
  # subcomponent that can neither be signed cleanly nor loaded once embedded. A
  # Release .appex statically links its dependencies and is self-contained.
  local products
  products="$(quicklook_build Release "$DIST_DIR/quicklook-dd")"
  quicklook_embed "$APP_BUNDLE" "$products"
  # Ad-hoc sign the embedded extensions; the app itself stays unsigned, matching
  # the default local flow. Ad-hoc extensions are not registered by pkd — this
  # is for bundle-structure parity and local inspection. package_app.sh produces
  # the Developer-ID build whose extensions the system actually registers.
  quicklook_sign_extensions "$APP_BUNDLE" "-" plain
}

launch_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

verify_launch() {
  /bin/sleep 1
  running_staged_app >/dev/null
}

running_staged_app() {
  /bin/ps -axo pid=,command= | /usr/bin/awk -v command="$EXECUTABLE_PATH" '
    {
      line = $0
      sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "", line)
      if (line == command) {
        print $1
        found = 1
      }
    }
    END { exit found ? 0 : 1 }
  '
}

stream_logs() {
  /usr/bin/log stream --info --predicate "process == '$APP_NAME'"
}

check_file_exists() {
  local path="$1"
  if [[ ! -f "$path" ]]; then
    echo "Missing required bundle file: $path" >&2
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

# Localization verification (find_lproj_dir, check_localizations) is shared with
# package_app.sh; the single definition lives in script/lib so the two staging
# scripts can't drift. It resolves APP_NAME/APP_BUNDLE/check_file_exists (defined
# above) at call time.
source "$ROOT_DIR/script/lib/localization_checks.sh"

# Quick Look extension build/embed/sign helpers, shared with package_app.sh and
# verify_quicklook.sh. Only invoked when HIMARKDOWN_WITH_QUICKLOOK=1.
source "$ROOT_DIR/script/lib/quicklook.sh"

check_bundle() {
  check_file_exists "$APP_BUNDLE/Contents/Info.plist"
  check_file_exists "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
  check_file_exists "$APP_BUNDLE/Contents/Resources/HiMarkdownIcon.icns"
  check_file_exists "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements"
  check_file_exists "$APP_BUNDLE/Contents/Resources/PrivacyInfo.xcprivacy"
  # MathJax is a MarkdownRender resource (loaded from that module's bundle, per
  # the staging note above); mermaid is a HiMarkdown-target resource. SwiftPM
  # emits each bundle in the standard macOS layout, so check the files where
  # SwiftPMResourceBundle's Bundle lookup finds them.
  check_file_exists "$APP_BUNDLE/Contents/Resources/${APP_NAME}_MarkdownRender.bundle/Contents/Resources/mathjax-svg.bundle.js"
  check_file_exists "$APP_BUNDLE/Contents/Resources/${APP_NAME}_${APP_NAME}.bundle/Contents/Resources/mermaid.bundle.js"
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
  check_plist_value "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements" "com.apple.security.files.user-selected.read-write" "true"
  check_plist_value "$APP_BUNDLE/Contents/Resources/HiMarkdown.entitlements" "com.apple.security.files.bookmarks.app-scope" "true"
  check_localizations
}

acquire_run_lock
if [[ "$MODE" != "--check-bundle" ]]; then
  stop_running_app
fi
build_app
stage_bundle

if [[ "${HIMARKDOWN_WITH_QUICKLOOK:-0}" == "1" ]]; then
  stage_quicklook_extensions
fi

if [[ "$MODE" != "--check-bundle" ]]; then
  launch_app
fi

case "$MODE" in
  --check-bundle)
    check_bundle
    ;;
  --verify)
    check_bundle
    verify_launch
    ;;
  --logs|--telemetry)
    stream_logs
    ;;
  --debug)
    /usr/bin/lldb -p "$(running_staged_app | /usr/bin/head -n 1)"
    ;;
  "")
    ;;
  *)
    echo "Unknown option: $MODE" >&2
    print_usage >&2
    exit 2
    ;;
esac
