#!/usr/bin/env bash
# Shared localization-verification helpers for the bundle-staging scripts
# (build_and_run.sh, package_app.sh). Sourced after the sourcing script defines
# APP_NAME, APP_BUNDLE, and a check_file_exists function — these helpers resolve
# those at call time, so the single definition here stays in sync across both
# scripts instead of drifting as two hand-maintained copies.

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
  local resource_root="$APP_BUNDLE/Contents/Resources/${APP_NAME}_${APP_NAME}.bundle/Contents/Resources"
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
