# Distribution (Developer ID)

This is the pipeline for producing a Hi Markdown build you can **send to other
people** to run outside the Mac App Store. It is distinct from two other flows:

- `script/build_and_run.sh` stages an **unsigned debug** bundle for local
  testing — not for distribution.
- `docs/app-store-submission.md` covers the **App Store** path (a signed `.pkg`
  validated by App Store Connect).

The Developer ID path here yields a signed, notarizable `.app` wrapped in a
`.dmg` for Apple silicon Macs running macOS 15 Sequoia or later. The app and both
Finder Quick Look extensions ship as arm64 executables.

## One command

```bash
./script/package_app.sh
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
notarize app (with NOTARY_PROFILE) ── submit ZIP, staple and validate the app
   │
   ▼
build DMG ── hdiutil UDZO, then sign the DMG
   │
   ▼
notarize DMG (with NOTARY_PROFILE) ── submit, staple, validate and assess the image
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

Signing alone is not enough for frictionless distribution: a downloaded,
un-notarized Developer ID app trips Gatekeeper, and the recipient must
right-click → **Open** once to run it. Notarization removes that friction.

Notarization needs Apple credentials, so it is opt-in. Create a keychain
profile once:

```bash
xcrun notarytool store-credentials hi-markdown-notary \
  --apple-id you@example.com \
  --team-id <your-team-id> \
  --password <app-specific-password>
```

Then run the pipeline with the profile name:

```bash
NOTARY_PROFILE=hi-markdown-notary ./script/package_app.sh
```

The script submits the signed app in a ZIP and waits for Apple to accept it.
It staples the ticket to the app before copying it into the DMG. It then signs
and submits the DMG, staples the DMG ticket, and checks both with Gatekeeper.

The app-specific password is generated at <https://account.apple.com> under
Sign-In and Security → App-Specific Passwords. The team ID must match the
Developer ID certificate used to sign the app.

## Installing the result

1. Open `dist/Hi-Markdown-<version>.dmg`.
2. Drag **Hi Markdown** onto the **Applications** shortcut.
3. Launch from Applications.

If the build was not notarized and was downloaded from the internet, the first
launch needs a right-click → **Open** (or **System Settings → Privacy &
Security → Open Anyway**). A notarized build launches directly.

## Overrides

| Variable | Effect |
| --- | --- |
| `SIGN_IDENTITY` | Use a specific signing identity instead of the first Developer ID Application identity in the keychain. Accepts a name or SHA-1 hash. |
| `NOTARY_PROFILE` | `notarytool` keychain profile name. When set, the build is notarized and stapled. |
