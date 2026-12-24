import Foundation

// Can an app in the sandbox take a file back that it has moved to the Trash itself?
var lines: [String] = []
func say(_ line: String) { lines.append(line) }
func info(_ url: URL) -> String {
    var data = stat()
    guard lstat(url.path, &data) == 0 else { return "lstat errno \(errno)" }
    let identity = (try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]))?.fileResourceIdentifier
    return "inode \(data.st_ino) mode \(String(data.st_mode, radix: 8)) identity \(identity.map { "\($0)" } ?? "none")"
}
func may(_ url: URL) -> String {
    var found: [String] = []
    for (name, mode) in [("exists", F_OK), ("reads", R_OK), ("writes", W_OK), ("enters", X_OK)] {
        found.append(access(url.path, mode) == 0 ? name : "\(name): errno \(errno)")
    }
    return found.joined(separator: ", ")
}
let files = FileManager.default
let home = URL(fileURLWithPath: String(cString: getpwuid(getuid()).pointee.pw_dir))
func tryPlace(_ name: String, _ folder: URL) {
    say("== \(name): \(folder.path)")
    say("folder: \(may(folder))")
    let trash = try? files.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: folder, create: false)
    say("its Trash: \(trash?.path ?? "none")")
    if let trash { say("before: \(may(trash))") }
    for item in ["note.md", "Sub", "link"] {
        let url = folder.appendingPathComponent(item)
        do {
            if item == "Sub" {
                try files.createDirectory(at: url, withIntermediateDirectories: true)
                try Data("in".utf8).write(to: url.appendingPathComponent("in.md"))
            } else if item == "link" {
                try files.createSymbolicLink(atPath: url.path, withDestinationPath: "nowhere.md")
            } else {
                try Data("text".utf8).write(to: url)
            }
            say("\(item) made: \(info(url))")
            var result: NSURL?
            try files.trashItem(at: url, resultingItemURL: &result)
            guard let trashed = result as URL? else { say("\(item): no address in the Trash"); continue }
            say("\(item) in the Trash: \(trashed.path) \(info(trashed)) \(may(trashed))")
            say("the Trash: \(may(trashed.deletingLastPathComponent()))")
            do { say("list: \(try files.contentsOfDirectory(atPath: trashed.deletingLastPathComponent().path).count)") }
            catch { say("list: \(error)") }
            do {
                try files.moveItem(at: trashed, to: url)
                say("\(item) RETURNS: \(info(url))")
            } catch {
                say("\(item) DOES NOT RETURN: \(error)")
            }
        } catch {
            say("\(item) FAILED: \(error)")
        }
    }
}
say("sandbox: \(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] ?? "no")  \(ProcessInfo.processInfo.operatingSystemVersionString)")
tryPlace("home", home.appendingPathComponent("Probe Notes"))
tryPlace("iCloud Drive", home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Probe Notes"))
tryPlace("disk", URL(fileURLWithPath: "/Volumes/Probe/Probe Notes"))
do { say("other folder: \(try files.contentsOfDirectory(atPath: home.appendingPathComponent("Documents").path).count)") }
catch { say("another folder is closed, as it should be: \((error as NSError).code)") }
try! lines.joined(separator: "\n").write(to: home.appendingPathComponent("Probe Notes/result.txt"), atomically: true, encoding: .utf8)
