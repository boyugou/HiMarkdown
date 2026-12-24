"""Which part of a test file crashes the compiler?"""
import re, subprocess, time
from pathlib import Path
path = Path("Tests/HiMarkdownTests/LinksToMovedFilesTests.swift")
whole = path.read_text()
def build(name, text):
    path.write_text(text)
    start = time.time()
    run = subprocess.run(["swift", "build", "--build-tests"], capture_output=True, text=True)
    out = run.stdout + run.stderr
    crash = "signal" in out
    errors = sorted(set(re.findall(r"error: .*", out)))[:3]
    print(f"{name}: {'CRASH' if crash else 'ok' if run.returncode == 0 else 'error'} {time.time() - start:.0f} s {'' if run.returncode == 0 else errors}", flush=True)
    return run.returncode == 0
lines, starts = whole.split("\n"), []
for i, line in enumerate(lines):
    if line.startswith("    func test"):
        while lines[i - 1].startswith("    ///"):
            i -= 1
        starts.append(i)
head = "\n".join(lines[:starts[0]]) + "\n"
tests = ["\n".join(lines[i:j]) + "\n" for i, j in zip(starts, starts[1:] + [len(lines)])]
tests[-1] = tests[-1].rstrip().removesuffix("}")
teardown = re.search(r"    override func setUpWithError.*?\n    }\n", head, re.S).group(0)
plain = head.replace(teardown, "")
build("empty", "import XCTest\n")
if build("without its own setUp", plain + "".join(tests) + "}\n"):
    print("the setUp is the cause")
build("helpers only", head + "}\n")
build("helpers without setUp", plain + "}\n")
for test in tests:
    build(re.search(r"func (\w+)", test).group(1), plain + test + "}\n")
path.write_text(whole)
