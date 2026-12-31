# Distribution (Developer ID)

This is the pipeline for producing a Hi Markdown build you can **send to other
people** to run outside the Mac App Store. It is distinct from two other flows:

- `script/build_and_run.sh` stages an **unsigned debug** bundle for local
  testing — not for distribution.
- `docs/app-store-submission.md` covers the **App Store** path (a signed `.pkg`
  validated by App Store Connect).

The Developer ID path here yields a signed, notarized `.app` wrapped in a
`.dmg` for Apple silicon Macs running macOS 15 Sequoia or later. The app and both
Finder Quick Look extensions ship as arm64 executables.

## When to release

Everybody who has the app gets every version, so versions are few and finished.

A regular version needs all of this:

- It has something new that a person notices and that works from beginning to end.
- Three weeks have passed since the last regular version.
- Its newest feature has been on `next` for a week, in use in the internal TestFlight
  group, and only corrections came after it.
- CI, the random edits, and the speed comparison pass on the commit.

Ship an urgent correction immediately and on its own. Start with the tag of
the affected release. The publisher builds the exact head of `origin/main`,
which can include unreleased work. Check the full diff from the tag before
using it so unrelated changes don’t ship with the fix.

These faults qualify for an urgent correction:

- Text or a file is lost or damaged.
- The app quits, does not start, or cannot open or save documents, for many people.
- The security of a person's files is at risk.

A version that waits for Apple's review stays there, unless it has one of those faults.

## Publish a GitHub release

Translate the strings that `python3 script/strings_check.py --every-language`
lists. Merge `next` into `main`. Make the version and build agree in `Packaging/Info.plist`, `project.yml`, and
`Apps/QuickLook/project.yml`. Add the version as the first numbered section
in [CHANGELOG.md](../CHANGELOG.md). Commit and push the release source, then
check that CI passes for that commit.

```bash
NOTARY_PROFILE=hi-markdown-notary ./script/publish_release.sh --dry-run
NOTARY_PROFILE=hi-markdown-notary ./script/publish_release.sh
```

The dry run checks the source, version, translations, GitHub access, CI, and
Apple keychain profile and prints the release notes. The publish command builds with one
compiler job by default, checks the stapled disk image and mounted app,
creates the GitHub release, then downloads the versioned DMG, stable download,
and checksum without credentials and compares them with the local files. At the
end it writes the version and the checksum into the
[Homebrew cask](https://github.com/boyugou/homebrew-tap/blob/main/Casks/hi-markdown.rb).
The tag and the cask's commit carry the GitHub account's noreply address.

The script retains its artifacts in `dist/releases/v<version>/`. To finish an
interrupted run from the same commit, repeat the publish command with
`--resume`. It verifies the saved DMG and uploads any missing draft assets.
The checksum and notarization receipts remain alongside the DMG. If an upload
left an unfinished placeholder on the draft, remove that placeholder from
the draft before resuming. The published download is immutable to the script.

## Package without publishing

```bash
NOTARY_PROFILE=hi-markdown-notary ./script/package_app.sh
```

This produces:

- `dist/Hi Markdown.app` — release build, Developer ID signed, hardened runtime.
- `dist/Hi-Markdown-<version>.dmg` — the app plus an `/Applications` drop
  target, signed.

The version comes from `CFBundleShortVersionString` in `Packaging/Info.plist`.

## Bundle check without signing

Most contributors will not have a Developer ID Application certificate. They
can still validate the release bundle layout, plist files, icon, privacy
manifest, SwiftPM resource bundle, MathJax/Mermaid assets, and advertised
localization tables:

```bash
./script/package_app.sh --check-bundle
```

This builds `dist/Hi Markdown.app` in release mode and stops before codesign,
DMG creation, notarization, or stapling.

## What the pipeline does

```
swift build -c release --arch arm64
   │
   ▼
assemble Hi Markdown.app   ── binary, Info.plist, icon, privacy manifest,
   │                          and the SwiftPM resource bundle that carries the
   │                          MathJax renderer (omitting it breaks math)
   ▼
codesign  ── Developer ID Application identity
   │          --options runtime (hardened runtime)
   │          --entitlements Packaging/HiMarkdown-DeveloperID.entitlements
   │          executable first, then the app (inside-out)
   ▼
verify    ── codesign --verify --deep --strict
   │          spctl assessment (reports "rejected: Unnotarized" until notarized)
   ▼
notarize app ── submit ZIP, staple and validate the app
   │
   ▼
build DMG ── hdiutil UDZO, then sign the DMG
   │
   ▼
notarize DMG ── submit, staple, validate and assess the image
```

### Entitlements

Developer ID builds sign against
`Packaging/HiMarkdown-DeveloperID.entitlements`, which is the sandbox set plus
`com.apple.security.cs.allow-jit`. The JIT entitlement is required because the
bundled MathJax renderer runs in JavaScriptCore, which needs JIT-capable memory
under the hardened runtime. The App Store build uses the separate
`Packaging/HiMarkdown.entitlements`, which deliberately omits JIT to remain free
of any hardened-runtime-loosening entitlements.

## Notarization

A distribution build requires a notarization profile. Create one interactively
and store its credentials in the keychain.

```bash
xcrun notarytool store-credentials hi-markdown-notary
```

For a local-only signed disk image, explicitly opt out of notarization.

```bash
./script/package_app.sh --no-notarize
```

The script submits the signed app in a ZIP and waits for Apple to accept it.
It staples the ticket to the app before copying it into the DMG. It then signs
and submits the DMG, staples the DMG ticket, and checks both with Gatekeeper.

Use a profile for the Apple Developer team that owns the signing certificate.

## Installing the result

1. Open `dist/Hi-Markdown-<version>.dmg`.
2. Drag **Hi Markdown** onto the **Applications** shortcut.
3. Launch from Applications.

## Overrides

| Variable | Effect |
| --- | --- |
| `SIGN_IDENTITY` | Use a specific signing identity instead of the first Developer ID Application identity in the keychain. Accepts a name or SHA-1 hash. |
| `NOTARY_PROFILE` | `notarytool` keychain profile name for notarization and stapling. |
| `BUILD_JOBS` | Number of local build jobs. The publication script defaults to one. |
