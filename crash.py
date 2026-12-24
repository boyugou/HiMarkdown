"""The fewest lines that crash the compiler, and which other way of writing them does not."""
import re, shlex, subprocess, json, time
FILE = "Tests/HiMarkdownTests/LinksToMovedFilesTests.swift"
start = time.time()
out = subprocess.run(["swift", "build", "--build-tests", "-v"], capture_output=True, text=True)
print("build", out.returncode, round(time.time() - start), flush=True)
out = out.stdout + out.stderr
line = [l for l in out.split("\n") if "/swiftc -module-name HiMarkdownTests " in l][-1]
command = [a for a in shlex.split(line) if a not in ("-enable-batch-mode", "-incremental", "-parseable-output")]
command += ["-disable-batch-mode", "-parseable-output", "-continue-building-after-errors"]
run = subprocess.run(command, capture_output=True, text=True)
text = run.stdout + run.stderr
decoder, began, bad = json.JSONDecoder(), {}, []
for m in re.finditer(r"(?m)^\d+\n(?=\{)", text):
    try: message, _ = decoder.raw_decode(text, m.end())
    except ValueError: continue
    if message.get("kind") == "began": began[message["pid"]] = message
    if message.get("kind") == "signalled" or message.get("exit-status", 0) != 0: bad.append(message)
print("files", len(began), "bad", len(bad), round(time.time() - start), flush=True)
def primary(m):
    a = m.get("command_arguments", [])
    return a[a.index("-primary-file") + 1] if "-primary-file" in a else ""
for m in bad: print("BAD", m.get("signal"), primary(began.get(m["pid"], {})), (m.get("output") or "")[:300])
one = next(m for m in began.values() if primary(m).endswith(FILE))
one = [one["command_executable"]] + one["command_arguments"]
original = open(FILE).read()
def compile(source):
    open(FILE, "w").write(source)
    r = subprocess.run(one, capture_output=True, text=True)
    errors = re.findall(r"error: .*", r.stdout + r.stderr)
    return r.returncode, errors[:2]
def crashes(source):
    code, _ = compile(source)
    return code < 0 or code > 1
t = time.time(); print("original", compile(original), round(time.time() - t, 1), flush=True)
def swap(*pairs):
    s = original
    for a, b in pairs:
        assert a in s, a
        s = s.replace(a, b)
    return s
maps = [("paths.map(place)", "paths.map { place($0) }"), ('["One.md", "Two.md", "map.png"].map(place)', '["One.md", "Two.md", "map.png"].map { place($0) }')]
search = [("""            (view as? SidebarOutlineView) ?? view?.subviews.lazy.compactMap { outline(in: $0) }.first
""", """            if let found = view as? SidebarOutlineView { return found }
            for part in view?.subviews ?? [] { if let found = outline(in: part) { return found } }
            return nil
""")]
order = [("        return (window, view, try XCTUnwrap(view.delegate as? SidebarListController).actions)", """        let list = try XCTUnwrap(view.delegate as? SidebarListController)
        return (window, view, list.actions)""")]
teardown = [("before = UserDefaults.standard.object(forKey: key)", "before = UserDefaults.standard.string(forKey: key)")]
bytes = [('Data("[b](Budget.md) caf".utf8) + [0xE9]', 'Data(Array("[b](Budget.md) caf".utf8) + [0xE9])')]
texts = [('["journey/Plan.md", "Index.md"].map { self.text($0) }', '[text("journey/Plan.md"), text("Index.md")]')]
for name, change in {"maps": maps, "search": search, "order": order, "teardown": teardown, "bytes": bytes, "texts": texts,
                     "all": maps + search + order + teardown + bytes + texts}.items():
    print("CHANGE", name, compile(swap(*change)), flush=True)
def smaller(parts, join):
    n = 2
    while len(parts) > 1 and time.time() - start < 2700:
        size = max(1, len(parts) // n); found = False
        for i in range(0, len(parts), size):
            rest = parts[:i] + parts[i + size:]
            if rest and crashes(join(rest)): parts, n, found = rest, max(n - 1, 2), True; break
        if not found:
            if size == 1: break
            n = min(len(parts), n * 2)
    return parts
members = re.split(r"(?m)^(?=    (?:///|private func|func|override func|private let))", original[:original.rindex("}")])
head, members = members[0], members[1:]
members = smaller(members, lambda p: head + "".join(p) + "}\n")
source = head + "".join(members) + "}\n"
print("MEMBERS", len(members), round(time.time() - start)); print(source, flush=True)
lines = smaller(source.split("\n"), "\n".join)
print("LINES", round(time.time() - start)); print("\n".join(lines))
