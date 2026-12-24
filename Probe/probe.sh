#!/bin/bash
set -ux
cd "$(dirname "$0")"
app=/tmp/MoveProbe.app; base="$HOME/Probe"
mkdir -p "$app/Contents/MacOS" "$base/Granted" "$base/Single"
hdiutil create -size 20m -fs APFS -volname Probe /tmp/probe.dmg && hdiutil attach /tmp/probe.dmg && mkdir -p /Volumes/Probe/Other
for n in a b c d; do echo -n "text $n" > "$base/Single/$n.md"; done; echo -n "in" > "$base/Granted/In.md"
swiftc -swift-version 5 main.swift -o "$app/Contents/MacOS/MoveProbe" || exit 1
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.moveprobe</string>
<key>CFBundleExecutable</key><string>MoveProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeRole</key><string>Editor</string>
<key>LSItemContentTypes</key><array><string>public.data</string><string>public.folder</string></array></dict></array>
</dict></plist>
P
cat > /tmp/probe.entitlements <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.files.user-selected.read-write</key><true/>
<key>com.apple.security.files.bookmarks.app-scope</key><true/>
</dict></plist>
P
codesign -s - -f --entitlements /tmp/probe.entitlements "$app"
# Started by the system, so that the rights of this shell do not count for it.
open -n -a "$app" "$base/Single/a.md" "$base/Single/b.md" "$base/Single/c.md" "$base/Single/d.md" "$base/Granted" /Volumes/Probe/Other
for _ in $(seq 60); do [ -e "$base/Granted/result.txt" ] && break; sleep 1; done
echo "=================== RESULT"
cat "$base/Granted/result.txt"; echo
ls -la "$base/Single" "$base/Granted" /Volumes/Probe/Other
echo "=================== END"
