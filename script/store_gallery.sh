#!/usr/bin/env bash
# Make the App Store pictures again, in every language of Packaging/Gallery:
#   script/store_gallery.sh IPHONE_SIMULATOR_ID IPAD_SIMULATOR_ID [CAPTURES]
#
# The Mac window is drawn offscreen and never appears on the desktop. The
# simulators run without the Simulator app. CAPTURES keeps the plain pictures;
# without it they go to a temporary folder.
set -euo pipefail

if [ $# -lt 2 ]; then
  sed -n '2,3p' "$0" >&2
  exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
iphone="$1"
ipad="$2"
captures="${3:-$(mktemp -d)}"
mkdir -p "$captures"
captures="$(cd "$captures" && pwd)"
derived="$root/.build/store-gallery"

swift build --build-tests
bundle="$(find "$(swift build --show-bin-path)" -maxdepth 1 -name 'HiMarkdownTests.xctest' | head -1)"
if [ -z "$bundle" ]; then
  echo "error: the Mac test bundle is missing" >&2
  exit 1
fi
for description in Packaging/Gallery/*.json; do
  language="$(basename "$description" .json)"
  HIMARKDOWN_GALLERY_OUTPUT="$captures" HIMARKDOWN_GALLERY_LANGUAGE="$language" \
    xcrun xctest -AppleLanguages "($language)" -XCTest HiMarkdownTests.StoreGalleryCaptureTests "$bundle"
done

xcodegen generate
xcodebuild -quiet -project HiMarkdown.xcodeproj -scheme HiMarkdown-iOS -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$derived" ONLY_ACTIVE_ARCH=YES ARCHS=arm64 build-for-testing
tests="$(find "$derived/Build/Products" -maxdepth 1 -name '*.xctestrun' | head -1)"
for simulator in "$iphone" "$ipad"; do
  xcrun simctl bootstatus "$simulator" -b
  xcrun simctl status_bar "$simulator" override --time 9:41 --batteryState charged --batteryLevel 100 \
    --wifiBars 3 --cellularBars 4
  TEST_RUNNER_HIMARKDOWN_GALLERY_OUTPUT="$captures" xcodebuild -quiet -xctestrun "$tests" \
    -destination "platform=iOS Simulator,id=$simulator" -only-testing:HiMarkdown-iOSUITests/StoreGalleryUITests \
    test-without-building
  xcrun simctl status_bar "$simulator" clear
done

uv run --with pillow python script/render_store_gallery.py "$captures" docs/images/store-gallery
echo "Captures: $captures"
