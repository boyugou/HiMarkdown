#!/usr/bin/env bash
# Export an iOS or macOS distribution build, optionally deliver it to TestFlight.
set -euo pipefail

usage() {
  echo "Usage: script/testflight.sh {ios|macos} {export|upload}"
}
if [[ ${1:-} == --help ]]; then usage; exit 0; fi
case "${1:-}/${2:-}" in
  ios/export|ios/upload|macos/export|macos/upload) ;;
  *) usage >&2; exit 64 ;;
esac

platform="$1"
action="$2"
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
base="$root/dist/testflight"
mkdir -p "$base"
out="$(mktemp -d "$base/$platform.XXXXXXXX")"
echo "TestFlight output: $out"

if [[ "$action" == upload || "$platform" == ios ]]; then
  : "${ASC_KEY_ID:?Set the App Store Connect API key ID}"
  : "${ASC_ISSUER_ID:?Set the App Store Connect issuer ID}"
  : "${ASC_KEY_PATH:?Set the absolute path to the API private key}"
  [[ -r "$ASC_KEY_PATH" ]] || { echo "Cannot read ASC_KEY_PATH" >&2; exit 1; }
fi

if [[ "$platform" == ios ]]; then
  : "${APPLE_TEAM_ID:?Set the Apple Developer team ID}"
  auth=(-allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH"
        -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
  xcodegen generate
  xcodebuild -project HiMarkdown.xcodeproj -scheme HiMarkdown-iOS \
    -jobs "${BUILD_JOBS:-4}" -configuration Release -destination 'generic/platform=iOS' \
    -archivePath "$out/HiMarkdown.xcarchive" "${auth[@]}" \
    DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_STYLE=Automatic archive
  options="$out/ExportOptions.plist"
  plutil -create xml1 "$options"
  plutil -insert method -string app-store-connect "$options"
  plutil -insert destination -string export "$options"
  plutil -insert teamID -string "$APPLE_TEAM_ID" "$options"
  plutil -insert signingStyle -string automatic "$options"
  plutil -insert manageAppVersionAndBuildNumber -bool NO "$options"
  xcodebuild -exportArchive -archivePath "$out/HiMarkdown.xcarchive" \
    -exportOptionsPlist "$options" -exportPath "$out/export" "${auth[@]}"
  package="$out/export/HiMarkdown-iOS.ipa"
else
  : "${MAS_APP_SIGN_IDENTITY:?Set the Apple Distribution signing identity}"
  : "${MAS_INSTALLER_SIGN_IDENTITY:?Set the Mac Installer Distribution signing identity}"
  profiles="${MAC_PROFILE_DIR:-$base/profiles}"
  app="$out/Hi Markdown.app"
  DIST_DIR="$out" ./script/package_app.sh --stage-app-store
  for resource in "$app"/Contents/Resources/*.bundle; do
    codesign --force --timestamp --sign "$MAS_APP_SIGN_IDENTITY" "$resource"
  done
  for target in QuickLookPreview QuickLookThumbnail Mac; do
    bundle="$app/Contents/PlugIns/$target.appex"
    entitlements="$out/$target.entitlements"
    if [[ "$target" == Mac ]]; then
      bundle="$app"
      cp Packaging/HiMarkdown.entitlements "$entitlements"
    else
      plutil -create xml1 "$entitlements"
      /usr/libexec/PlistBuddy -c 'Add :com.apple.security.app-sandbox bool true' "$entitlements"
    fi
    profile="$bundle/Contents/embedded.provisionprofile"
    cp "$profiles/$target.provisionprofile" "$profile"
    decoded="$out/$target.profile.plist"
    security cms -D -i "$profile" -o "$decoded"
    plist=/usr/libexec/PlistBuddy
    identifier="$("$plist" -c 'Print :Entitlements:com.apple.application-identifier' "$decoded")"
    team="$("$plist" -c 'Print :Entitlements:com.apple.developer.team-identifier' "$decoded")"
    bundle_id="$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")"
    [[ "$identifier" == "$team.$bundle_id" ]] || { echo "Wrong profile for $bundle_id" >&2; exit 1; }
    "$plist" -c "Add :com.apple.application-identifier string $identifier" "$entitlements"
    "$plist" -c "Add :com.apple.developer.team-identifier string $team" "$entitlements"
    codesign --force --timestamp --sign "$MAS_APP_SIGN_IDENTITY" --entitlements "$entitlements" "$bundle"
  done
  codesign --verify --deep --strict --all-architectures "$app"
  package="$out/HiMarkdown.pkg"
  productbuild --component "$app" /Applications --sign "$MAS_INSTALLER_SIGN_IDENTITY" "$package"
  pkgutil --check-signature "$package"
fi

echo "Exported $package"
if [[ "$action" == upload ]]; then
  auth=(--api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID" --p8-file-path "$ASC_KEY_PATH")
  xcrun altool --validate-app -f "$package" --type "$platform" "${auth[@]}"
  xcrun altool --upload-app -f "$package" --type "$platform" "${auth[@]}"
fi
