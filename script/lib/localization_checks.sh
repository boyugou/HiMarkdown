#!/usr/bin/env bash
# Shared localization-verification helpers for the bundle-staging scripts
# (build_and_run.sh, package_app.sh). Sourced after the sourcing script defines
# APP_NAME, APP_BUNDLE, and a check_file_exists function — these helpers resolve
# those at call time, so the single definition here stays in sync across both
# scripts instead of drifting as two hand-maintained copies.

# SwiftPM's native and Xcode build systems can produce flat and macOS-style
# resource bundles respectively. Foundation supports both layouts at runtime.
bundle_resource_root() {
  local bundle="$1"
  if [[ -d "$bundle/Contents/Resources" ]]; then
    printf '%s\n' "$bundle/Contents/Resources"
  else
    printf '%s\n' "$bundle"
  fi
}

check_renderer_resources() {
  local bundles="$APP_BUNDLE/Contents/Resources"
  check_file_exists "$(bundle_resource_root "$bundles/${APP_NAME}_MarkdownRender.bundle")/mathjax-svg.bundle.js"
  check_file_exists "$(bundle_resource_root "$bundles/${APP_NAME}_${APP_NAME}.bundle")/mermaid.bundle.js"
}

find_lproj_dir() {
  local resource_root="$1"
  local localization="$2"
  local lowercase
  lowercase="$(/usr/bin/tr '[:upper:]' '[:lower:]' <<<"$localization")"

  local candidates=(
    "$resource_root/$localization.lproj"
    "$resource_root/$lowercase.lproj"
  )

  local candidate
  for candidate in "${candidates[@]}"; do
    if [[ -d "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done

  return 1
}

check_localizations() {
  local plist_path="$APP_BUNDLE/Contents/Info.plist"
  local resource_root
  resource_root="$(bundle_resource_root "$APP_BUNDLE/Contents/Resources/${APP_NAME}_${APP_NAME}.bundle")"
  local localizations
  localizations="$(/usr/libexec/PlistBuddy -c "Print :CFBundleLocalizations" "$plist_path" | /usr/bin/sed -n 's/^[[:space:]]*//; /^$/d; /Array {/d; /}/d; p')"

  while IFS= read -r localization; do
    [[ -n "$localization" ]] || continue
    local lproj_dir
    if ! lproj_dir="$(find_lproj_dir "$resource_root" "$localization")"; then
      echo "Missing localization directory for $localization under $resource_root" >&2
      exit 1
    fi
    check_file_exists "$lproj_dir/Localizable.strings"
  done <<<"$localizations"
}
