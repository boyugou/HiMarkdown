#!/bin/bash
# Whether this machine protects the Trash from an app without a sandbox and without rights.
set -u
csrutil status
app=/tmp/Control.app; mkdir -p "$app/Contents/MacOS"
touch "$HOME/.Trash/old.txt"
cat > /tmp/control.swift <<'S'
import Foundation
var lines: [String] = []
for path in [".Trash", "Library/Safari", "Library/Mail", "Desktop", "Documents"] {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(path)
    do { lines.append("\(path): lists \(try FileManager.default.contentsOfDirectory(atPath: url.path).count)") } catch { lines.append("\(path): \((error as NSError).code) \(((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)?.code ?? 0)") }
}
let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash/old.txt")
do { try FileManager.default.moveItem(at: file, to: URL(fileURLWithPath: "/tmp/old.txt")); lines.append("takes an old file out") } catch { lines.append("cannot take an old file out: \(error)") }
try! lines.joined(separator: "\n").write(toFile: "/tmp/control.txt", atomically: true, encoding: .utf8)
S
swiftc /tmp/control.swift -o "$app/Contents/MacOS/Control"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.example.control</string><key>CFBundleExecutable</key><string>Control</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>
P
codesign -s - -f "$app"
open -W -n "$app" & for _ in $(seq 60); do [ -e /tmp/control.txt ] && break; sleep 1; done
echo "=================== RESULT"; cat /tmp/control.txt; echo; echo "=================== END"
