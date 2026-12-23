#!/usr/bin/env bash
# Fast static checks: no build, no launch, tracked files only. Run before every
# push; it finishes in seconds. Product behavior is tested in Swift/XCTest.
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

FAILURES=0
fail() { echo "  FAIL: $*" >&2; FAILURES=$((FAILURES + 1)); }
section() { echo "==> $1"; }

# Vendored bundles, third-party spec fixtures, and this script (its patterns would match itself).
SCAN_EXCLUDES=(':!Sources/*/Resources/*.js' ':!script/static_checks.sh' ':!Tests/HiMarkdownTests/Fixtures/commonmark-spec-*.json')

section "Credentials"
CRED_PATTERN='-----BEGIN [A-Z ]*PRIVATE KEY-----|gh[pousr]_[A-Za-z0-9]{36,}|[g]ithub_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9]{32,}|sk-ant-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{35}'
hits="$(git grep -l -I -E -e "$CRED_PATTERN" -- . ':!script/static_checks.sh' || true)"
[[ -z "$hits" ]] || fail "credential-shaped text in tracked files:"$'\n'"$hits"
hits="$(git ls-files | grep -E '\.(p8|p12|pfx|pem|mobileprovision|provisionprofile|cer|key|keychain-db)$|(^|/)\.env|(^|/)id_(rsa|ed25519)' || true)"
[[ -z "$hits" ]] || fail "tracked key or credential files:"$'\n'"$hits"

section "Email addresses"
EMAIL_ALLOWED='@(example\.(com|org|net)|b\.com|b\.example|y\.org|domain\.tld|users\.noreply\.[a-z.]+)$|@[0-9]+x\.[a-z]+$'
hits="$(git grep -h -o -I -E '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' -- . "${SCAN_EXCLUDES[@]}" | sort -u | grep -v -E "$EMAIL_ALLOWED" || true)"
[[ -z "$hits" ]] || fail "unexpected email addresses (use example.com placeholders):"$'\n'"$hits"

section "Local paths"
PATH_ALLOWED=':(/Users/(example|alex|you|user|name|me|x)|/home/runner)$'
hits="$(git grep -n -o -I -E '/Users/[A-Za-z0-9._-]+|/private/var/folders|/home/[a-z0-9._-]+' -- . "${SCAN_EXCLUDES[@]}" | grep -v -E "$PATH_ALLOWED" || true)"
[[ -z "$hits" ]] || fail "machine-local paths in tracked files:"$'\n'"$hits"

section "Repository hygiene"
hits="$(git ls-files | grep -E '\.xcodeproj/|(^|/)CLAUDE\.local\.md$|(^|/)(\.DS_Store|Thumbs\.db|desktop\.ini)$|(^|/)(dist|DerivedData|BenchmarkResults|perf-fixtures|\.codex|\.claude|\.swiftpm|\.build)/|(^|/)(CLAUDE|ROADMAP|ENGINEERING_TRAPS)\.md$|\.(xcarchive|xcresult|dSYM)/|\.(ipa|dmg|pkg)$' || true)"
[[ -z "$hits" ]] || fail "generated or machine-local files are tracked:"$'\n'"$hits"
hits="$(git ls-files -s script | awk '$1 != "100755" && $4 ~ /^script\/[^\/]+\.sh$/ {print $4}' || true)"
[[ -z "$hits" ]] || fail "scripts without the executable bit:"$'\n'"$hits"
hits="$(git grep -n -I -E '^(<<<<<<<|>>>>>>>) ' -- . "${SCAN_EXCLUDES[@]}" ':!docs' || true)"
[[ -z "$hits" ]] || fail "merge conflict markers:"$'\n'"$hits"
hits="$(git ls-files -z | xargs -0 ls -l 2>/dev/null | awk '$5 > 4000000 {print $9, $5}' || true)"
[[ -z "$hits" ]] || fail "tracked files over 4 MB:"$'\n'"$hits"
# Source files describe behavior in words; literal emoji belong in tests and samples only.
hits="$(git grep -n -I -P '[\x{1F300}-\x{1FAFF}\x{2600}-\x{27BF}]' -- Sources Apps ':!Sources/*/Resources' ':!Sources/MarkdownCore/EmojiShortcodes.swift' ':!Apps/iOSTests' ':!Apps/iOSUITests' || true)"
[[ -z "$hits" ]] || fail "emoji in source files:"$'\n'"$hits"

section "Public repository and platform scope"
for required in README.md CONTRIBUTING.md LICENSE NOTICE script/run_benchmarks.sh script/capture_benchmarks.sh; do
  git --literal-pathspecs ls-files --error-unmatch -- "$required" >/dev/null 2>&1 && [[ -f "$required" ]] ||
    fail "missing tracked repository file: $required"
done
grep -q 'Apache License' LICENSE && grep -q 'Version 2.0, January 2004' LICENSE &&
  grep -q 'Hi Markdown' NOTICE && grep -q 'Apache License, Version 2.0' NOTICE ||
  fail "LICENSE and NOTICE must identify the project's Apache 2.0 license"
git check-ignore -q BenchmarkResults/results.log || fail "local benchmark logs must be ignored"
hits="$(git grep -l -I -i -E 'typ[o]ra|git[l]ab|sol[a]rized|markdown-[i]t' -- . \
  ':!Sources/*/Resources/*.bundle.js' || true)"
[[ -z "$hits" ]] || fail "unrelated product names in tracked files:"$'\n'"$hits"
hits="$(git grep -n -I -i -E 'watchos|tvos' -- project.yml Apps/QuickLook/project.yml Package.swift || true)"
[[ -z "$hits" ]] || fail "unsupported platform in build manifest:"$'\n'"$hits"
hits="$(git grep -n -I -E '^[[:space:]]*(@[[:alnum:]_]+[[:space:]]+)*import[[:space:]]+(WatchKit|ClockKit|CarPlay|TVUIKit|TVMLKit)([[:space:].]|$)' -- ':(glob)Sources/**/*.swift' ':(glob)Apps/**/*.swift' || true)"
[[ -z "$hits" ]] || fail "unsupported platform framework:"$'\n'"$hits"

section "Swift source size and packaged resource access"
# Count physical lines consistently across targets. Tests check responsibility boundaries.
while IFS= read -r -d '' file; do
  case "$file" in
    Sources/*) limit=700 ;;
    Apps/iOS/*|Apps/ShareExtension/*|Apps/QuickLook/*) limit=800 ;;
    Tests/*|Apps/iOSTests/*|Apps/iOSUITests/*) limit=2000 ;;
    *) continue ;;
  esac
  [[ -f "$file" ]] || continue
  count="$(awk 'END {print NR}' "$file")"
  [[ "$count" -le "$limit" ]] || fail "$file has $count lines (limit $limit)"
done < <(git ls-files -z '*.swift')
# The generated SwiftPM accessor can trap in the staged app. Comments may
# explain the restriction; executable references must use the bundle resolver.
hits="$(git grep -n -I -E 'Bundle[[:space:]]*\.[[:space:]]*module' -- ':(glob)Sources/**/*.swift' |
  awk '{sub(/\/\/.*/, ""); if ($0 ~ /Bundle[[:space:]]*\.[[:space:]]*module/) print}' || true)"
[[ -z "$hits" ]] || fail "packaged resource access must use SwiftPMResourceBundle:"$'\n'"$hits"

section "CI verification"
# Read the workflow as data so job names, step labels, runner versions and
# formatting can change without requiring updates to the guard.
if ! ruby -ryaml -e '
  workflow = YAML.safe_load(File.read(".github/workflows/ci.yml"), aliases: true)
  triggers = workflow["on"] || workflow[true] # YAML 1.1 parses on as a boolean.
  abort "CI must verify pull requests and main pushes" unless triggers.is_a?(Hash) &&
    triggers.key?("pull_request") && Array(triggers.dig("push", "branches")).include?("main")
  # What runs for every commit on main, where the scope job always answers true.
  on_main = lambda do |item|
    condition = item["if"].to_s
    condition.empty? || condition.include?("needs.scope.outputs.app == \x27true\x27") && !condition.include?("&&")
  end
  commands = workflow.fetch("jobs").values.flat_map do |job|
    runners = [job["runs-on"]] + Array(job.dig("strategy", "matrix", "include")).map { |entry| entry["runner"] }
    next [] unless runners.any? { |runner| runner.to_s.match?(/macos|xcode/) } && on_main.call(job)
    job.fetch("steps").select { |step| on_main.call(step) && !step["continue-on-error"] }
      .flat_map { |step| step["run"].to_s.lines.map(&:strip) }
  end
  required = [/^\.\/script\/static_checks\.sh(?:\s|$)/, /^\.\/script\/swift_checks\.sh( check)?$/,
    /^swift test(?:\s|$)/, /^\.\/script\/ios_test\.sh(?:\s|$)/, /^\.\/script\/app_store_preflight\.sh(?:\s|$)/]
  required.each do |gate|
    abort "Missing macOS CI gate: #{gate.inspect}" unless commands.any? { |command| gate.match?(command) }
  end
'; then
  fail "CI must run the verification workflow"
fi

section "Shell scripts and property lists"
for script in script/*.sh script/lib/*.sh; do
  bash -n "$script" 2>/dev/null || fail "$script has a bash syntax error"
done
while IFS= read -r plist; do
  [[ -f "$plist" ]] || continue
  plutil -lint "$plist" >/dev/null 2>&1 || fail "$plist is not a valid property list"
done < <(git ls-files '*.plist' '*.entitlements' '*.xcprivacy')
while IFS= read -r strings; do
  [[ -f "$strings" ]] || continue
  plutil -lint "$strings" >/dev/null 2>&1 || fail "$strings is not a valid strings file"
done < <(git ls-files '*.strings')
python3 script/strings_check.py || fail "a string of the iPhone app has no Simplified Chinese translation"
python3 script/store_listing.py || fail "an App Store listing text is missing, too long or out of date"

section "Source and project rules"
hits="$(git grep -n -I -E -e '(^|[^A-Za-z])(as|try)! ' -- 'Sources/*.swift' 'Apps/*.swift' ':!Apps/iOSTests' ':!Apps/iOSUITests' || true)"
[[ -z "$hits" ]] || fail "a forced cast or try can end the app on unexpected input:"$'\n'"$hits"
# These keys put the app's own folder in Files.
for key in LSSupportsOpeningDocumentsInPlace UIFileSharingEnabled; do
  grep -Eq "^ *$key: true" project.yml || fail "project.yml no longer sets $key"
done
menus='File|Export|Edit|Format|Paragraph|View|Theme|Window'
hits="$(git grep -n -I -E -e "\`($menus)[^\`]*\.\.\.[^\`]*\`|→ *\`[^\`]*\.\.\.[^\`]*\`" -- README.md CONTRIBUTING.md 'docs/*.md' || true)"
[[ -z "$hits" ]] || fail "a menu label uses three periods instead of an ellipsis:"$'\n'"$hits"

section "Interface spacing and corner radii"
# Interface code names a step of the scale in InterfaceMetrics.swift. A line that needs another
# number says why after "scale: allow".
hits="$(git grep -n -I -E \
  -e '\.padding\((\.[A-Za-z]+, *|\[[^]]*\], *)?-?[1-9]' \
  -e '(Stack|Grid|GridItem)\([^)]*[sS]pacing: *-?[1-9]' \
  -e '^ *(spacing|horizontalSpacing|verticalSpacing): *-?[1-9]' \
  -e '\.(spacing|cornerRadius) = [1-9]' \
  -e '\.setCustomSpacing\([1-9]' \
  -e '([cC]ornerRadius: *|\.cornerRadius\(|[xy]Radius: *)[1-9]' \
  -- 'Sources/*.swift' 'Apps/*.swift' ':!Apps/iOSTests' ':!Apps/iOSUITests' | grep -v 'scale: allow' || true)"
[[ -z "$hits" ]] || fail "a literal gap or radius; use Spacing or CornerRadius:"$'\n'"$hits"

section "Platform floors agree"
mac_floor="$(sed -n 's/.*\.macOS(\.v\([0-9]*\)).*/\1/p' Package.swift | head -1)"
ios_floor="$(sed -n 's/.*\.iOS(\.v\([0-9]*\)).*/\1/p' Package.swift | head -1)"
if [[ -z "$mac_floor" || -z "$ios_floor" ]]; then
  fail "could not read the platform floors from Package.swift"
else
  plist_floor="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Packaging/Info.plist 2>/dev/null)"
  [[ "$plist_floor" == "$mac_floor.0" ]] || fail "Packaging/Info.plist LSMinimumSystemVersion is $plist_floor, Package.swift says macOS $mac_floor"
  for manifest in Apps/QuickLook/project.yml; do
    bad="$(grep -E 'macOS: "|deploymentTarget: "' "$manifest" | grep -v "\"$mac_floor.0\"" || true)"
    [[ -z "$bad" ]] || fail "$manifest deployment target differs from macOS $mac_floor: $bad"
  done
  bad="$(grep -E 'iOS: "|deploymentTarget: "' project.yml | grep -v "\"$ios_floor.0\"" || true)"
  [[ -z "$bad" ]] || fail "project.yml deployment target differs from iOS $ios_floor: $bad"
  for script in script/build_and_run.sh script/package_app.sh; do
    grep -q "\"LSMinimumSystemVersion\" \"$mac_floor.0\"" "$script" || fail "$script does not assert LSMinimumSystemVersion $mac_floor.0"
  done
fi

section "Localizations"
localizations="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleLocalizations' Packaging/Info.plist 2>/dev/null | sed -n 's/^[[:space:]]*//; /^$/d; /Array {/d; /}/d; p')"
count="$(printf '%s\n' "$localizations" | grep -c . || true)"
[[ "$count" -ge 30 ]] || fail "only $count advertised localizations; the product floor is 30"
while IFS= read -r lang; do
  [[ -n "$lang" ]] || continue
  lower="$(printf '%s' "$lang" | tr '[:upper:]' '[:lower:]')"
  [[ -f "Sources/HiMarkdown/Resources/$lang.lproj/Localizable.strings" || -f "Sources/HiMarkdown/Resources/$lower.lproj/Localizable.strings" ]] \
    || fail "no Localizable.strings for advertised localization $lang"
done <<<"$localizations"

section "Markdown links and the docs index"
# Relative links to files outside fenced code and inline code must resolve. Prose that shows
# link syntax (`[text](url)`) is not a file reference, so only targets that
# look like repository paths are checked.
while IFS= read -r file; do
  case "$file" in
    Samples/*|Tests/*|docs/markdown-feature-reference.md) continue ;;
    docs/spec/*) [[ "$file" == "docs/spec/README.md" ]] || continue ;;
  esac
  dir="$(dirname "$file")"
  while IFS= read -r link; do
    case "$link" in http://*|https://*|mailto:*|data:*|\#*|'') continue ;; esac
    target="${link%%#*}"
    target="${target%%\?*}"
    [[ "$target" =~ (\.(md|swift|sh|yml|yaml|json|png|jpg|svg|pdf|txt|plist|html)|/)$ ]] || continue
    if [[ "$target" == /* ]]; then path="$ROOT_DIR$target"; else path="$dir/$target"; fi
    if [[ ! -e "$path" ]] || ! git --literal-pathspecs ls-files --error-unmatch -- "$path" >/dev/null 2>&1; then
      fail "$file links to a missing or untracked path: $link"
    fi
  done < <(awk '/^[[:space:]]*```/ { fence = !fence; next } !fence' "$file" | sed -E 's/`[^`]*`//g' | grep -o -E '\]\([^)[:space:]]+\)' | sed -E 's/^\]\(//; s/\)$//')
done < <(git -c core.quotePath=false ls-files '*.md')
while IFS= read -r doc; do
  name="$(basename "$doc")"
  [[ "$name" == "README.md" ]] && continue
  grep -q "$name" docs/README.md || fail "docs/README.md does not link $doc"
done < <(git ls-files | grep -E '^docs/[^/]+\.md$')

section "Product specification status"
statuses=0
while IFS= read -r doc; do
  [[ "$doc" == "docs/spec/README.md" ]] && continue
  if status_count="$(awk '
    /^\*\*Status:/ {
      count++
      label = $0
      sub(/^\*\*Status:(\*\*)?[[:space:]]*/, "", label)
      sub(/[^A-Za-z].*/, "", label)
      if (label !~ /^(Supported|Partial|Planned)$/) {
        print FILENAME ":" FNR ": invalid status: " $0 > "/dev/stderr"
        bad = 1
      }
    }
    END {print count + 0; exit (bad || count == 0)}
  ' "$doc")"; then
    statuses=$((statuses + status_count))
  else
    fail "$doc must use Supported, Partial or Planned status labels"
  fi
done < <(git ls-files 'docs/spec/*.md')
[[ "$statuses" -gt 50 ]] || fail "the product specification is missing its feature status inventory"

echo
if [[ "$FAILURES" -eq 0 ]]; then
  echo "Static checks passed."
else
  echo "Static checks failed: $FAILURES problem(s)." >&2
  exit 1
fi
