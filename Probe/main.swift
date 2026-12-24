import AppKit

// What may an app in the sandbox do with a single file that somebody has opened in it, and with a folder?
var lines: [String] = []
@MainActor func say(_ line: String) { lines.append(line) }
let files = FileManager.default
func state(_ url: URL) -> String {
    guard let data = try? Data(contentsOf: url) else { return "\(url.lastPathComponent): unreadable or missing (errno \(access(url.path, F_OK) == 0 ? 0 : errno))" }
    return "\(url.lastPathComponent): \(String(decoding: data, as: UTF8.self).debugDescription)"
}
@MainActor func attempt(_ name: String, _ from: URL, _ to: URL, _ work: () throws -> Void) {
    do { try work(); say("\(name): WORKS   from \(state(from)), to \(state(to))") }
    catch {
        let e = error as NSError
        let needsConfirmation = (error as? CocoaError)?.code == .fileWriteNoPermission
        say("\(name): ERROR \(e.domain) \(e.code) under it \(e.userInfo[NSUnderlyingErrorKey].map { "\($0)" } ?? "none"); needsConfirmation \(needsConfirmation); from \(state(from)), to \(state(to))")
    }
}
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    var urls: [URL] = []
    func application(_ application: NSApplication, open urls: [URL]) {
        self.urls += urls
        if self.urls.count >= 6 { run() }
    }
    func run() {
        let singles = urls.filter { $0.pathExtension == "md" }.sorted { $0.path < $1.path }
        let folder = urls.first { $0.path.hasSuffix("/Granted") }!, disk = urls.first { $0.path.hasSuffix("/Other") }!
        say("sandbox: \(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] ?? "no")  \(ProcessInfo.processInfo.operatingSystemVersionString)")
        let a = singles[0], b = singles[1], c = singles[2], d = singles[3]
        attempt("save a single file", a, a) { try Data("saved".utf8).write(to: a, options: .atomic) }
        let new = a.deletingLastPathComponent().appendingPathComponent("New.md")
        attempt("rename a single file", a, new) { try files.moveItem(at: a, to: new) }
        let hidden = a.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).rename")
        attempt("rename through a temporary name", a, hidden) { try files.moveItem(at: a, to: hidden) }
        let inFolder = folder.appendingPathComponent("b.md")
        attempt("move a single file into a folder that is open", b, inFolder) { try files.moveItem(at: b, to: inFolder) }
        attempt("save it there", inFolder, inFolder) { try Data("saved".utf8).write(to: inFolder, options: .atomic) }
        attempt("move it back to where it was", inFolder, b) { try files.moveItem(at: inFolder, to: b) }
        let onDisk = disk.appendingPathComponent("c.md")
        attempt("move a single file to another disk", c, onDisk) { try files.moveItem(at: c, to: onDisk) }
        let renamed = folder.appendingPathComponent("Renamed.md"), old = folder.appendingPathComponent("In.md")
        attempt("rename in a folder that is open", old, renamed) { try files.moveItem(at: old, to: renamed) }
        let copy = d.deletingLastPathComponent().appendingPathComponent("d copy.md")
        attempt("make a copy beside a single file", d, copy) { try Data("copy".utf8).write(to: copy, options: .withoutOverwriting) }
        try! lines.joined(separator: "\n").write(to: folder.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }
}
let delegate = MainActor.assumeIsolated { Delegate() }
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
