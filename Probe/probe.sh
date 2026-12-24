#!/bin/bash
set -ux
cd "$(dirname "$0")"
app=/tmp/TrashProbe.app
mkdir -p "$app/Contents/MacOS" "$HOME/Probe Notes" "$HOME/Library/Mobile Documents/com~apple~CloudDocs/Probe Notes"
hdiutil create -size 20m -fs APFS -volname Probe /tmp/probe.dmg && hdiutil attach /tmp/probe.dmg
mkdir -p "/Volumes/Probe/Probe Notes"
swiftc main.swift -o "$app/Contents/MacOS/TrashProbe"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.trashprobe</string>
<key>CFBundleExecutable</key><string>TrashProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
cat > /tmp/probe.entitlements <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.files.user-selected.read-write</key><true/>
<key>com.apple.security.files.bookmarks.app-scope</key><true/>
<key>com.apple.security.temporary-exception.files.home-relative-path.read-write</key>
<array><string>/Probe Notes/</string><string>/Library/Mobile Documents/com~apple~CloudDocs/Probe Notes/</string></array>
<key>com.apple.security.temporary-exception.files.absolute-path.read-write</key>
<array><string>/Volumes/Probe/Probe Notes/</string></array>
</dict></plist>
P
codesign -s - -f --entitlements /tmp/probe.entitlements "$app"
# Started by the system, so that the rights of this shell do not count for it.
open -W -n "$app" & waiting=$!
for _ in $(seq 60); do [ -e "$HOME/Probe Notes/result.txt" ] && break; sleep 1; done
kill $waiting 2>/dev/null
echo "=================== RESULT"
cat "$HOME/Probe Notes/result.txt"
echo
log show --last 3m --predicate 'eventMessage CONTAINS "TrashProbe" AND (eventMessage CONTAINS "deny" OR eventMessage CONTAINS "kTCC")' --style compact | cut -c1-300 | tail -40
