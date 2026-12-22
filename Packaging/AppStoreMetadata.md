# App Store Metadata

This is the working App Store Connect metadata draft for Hi Markdown. Keep it accurate to the shipped product before submission.

## App Name

Hi Markdown

## Listing Text

The subtitle, promotional text, descriptions, keywords, and what is new in this version live in
[`Listing`](Listing), one file per language. [English](Listing/en-US.json) is the source and
[Simplified Chinese](Listing/zh-Hans.json) follows every change to it. The other languages are translated once,
before a release, and each file names the English text it was made from. `python3 script/store_listing.py` checks
lengths, lists, and names; with `--every-language` it also needs every language to be up to date.

The listing covers every language of the app that the App Store offers. It offers no Persian, Filipino, or
Swahili page. Spanish is also shown in Mexico and the rest of Latin America, and French in Canada.

## Category

Productivity

## Privacy

Hi Markdown does not track users and does not require an account.

The app works with local, user-selected files. It uses the macOS sandbox and security-scoped bookmarks so it can reopen files that the user has explicitly granted access to. Preferences and recent document references may be stored locally with UserDefaults. File timestamps may be read for document safety and conflict detection.

The app does not collect personal data, does not send document contents to a server, and does not include third-party analytics in the current packaging metadata.

Diagnostics are local only. Hi Markdown uses Apple unified logging for coarse lifecycle events such as launch, external document open, and termination decisions. It does not log document contents, does not log file paths, and does not send diagnostics over the network. These logs are intended for local troubleshooting and crash investigation through Apple's system logging tools, not for remote analytics.

## Review Notes

Hi Markdown is a sandboxed macOS Markdown editor.

Reviewers can use the editor as soon as it launches. To exercise the native Mac
workflow, open a Markdown file or paste the [Tidepool Notebook sample](../Samples/tidepool-notebook.md)
into a new document. Change a cell in the rendered table, use Tab to move to the
next cell, and switch to Source Code Mode with the toolbar. Save to a folder
you choose, then reopen the file. The Help menu links to the privacy policy.
The embedded Quick Look extensions preview Markdown files in Finder.

Attach a short recording made using the native Mac candidate to the version’s
**App Review Information** section. Use sample documents and capture the app
window to keep private desktop and document content out of the recording. Check
that App Store Connect has finished processing the attachment before submitting.

## Support URL

https://boyugou.github.io/HiMarkdown/support.html

## Marketing URL

https://boyugou.github.io/HiMarkdown/

## Privacy Policy URL

https://boyugou.github.io/HiMarkdown/privacy.html

## Store Gallery

The first card shows the editing surface in use. The second shows a different
workflow on each device. The Mac gallery closes with an editable Markdown source view. The captions and frames sit outside the real app captures.

The [English gallery](../docs/images/store-gallery/) is prepared for the next
editable store version. App Store Connect locks screenshots while an update
is waiting for review. The gallery files are separate from the app binary.
[Apple's review status reference](https://developer.apple.com/help/app-store-connect/reference/app-information/app-and-submission-statuses/)

| Device | Image order | Capture source |
| --- | --- | --- |
| Mac | Edit the formatted page, Find your place in a long draft, See the Markdown source | The active table cell is the 0.1.42 editor drawn offscreen. The outline and source views are approved 0.1.5 captures showing those same workflows. |
| iPhone | Edit right on the page, Jump to any heading | 0.1.42 on an iPhone 17 Pro simulator, and the previously approved outline capture. |
| iPad | Edit the formatted page, See your diagrams inline | Both images are from 0.1.42 on an iPad Pro 13-inch simulator. |

The order and layout are in [the gallery renderer](../script/render_store_gallery.py).
Run it on macOS with `uv run --with pillow python script/render_store_gallery.py INPUT OUTPUT`.
The renderer lists the capture filenames it expects. To regenerate the Mac
table capture, set `HIMARKDOWN_CAPTURE_STORE_GALLERY` to an existing output
folder and run `swift test --filter StoreGalleryCaptureTests`. For mobile
captures, launch the iOS build in a disposable simulator with
`SIMCTL_CHILD_HIMARKDOWN_ISOLATED_STORE=1`, `SIMCTL_CHILD_HIMARKDOWN_OPEN_SAMPLE=1`,
and `SIMCTL_CHILD_HIMARKDOWN_SAMPLE_FILE` pointing to a demo file. The suite
uses the [Tidepool Notebook](../Samples/tidepool-notebook.md) and the [Coastal Survey](../Samples/coastal-survey.md) diagram demo. Check the current required slots
before uploading. [Apple's screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

## Submission Checklist

- Confirm the submitted binary is signed with the correct distribution identity.
- Confirm sandbox entitlements match App Store policy.
- Confirm privacy answers match `Packaging/PrivacyInfo.xcprivacy`.
- Confirm app icon assets are present and referenced by the bundle.
- Confirm all support and marketing URLs are live.
- Confirm screenshots match the shipped UI.
- Confirm the app opens, edits, and saves plain Markdown files without requiring network access.
- Confirm no tracking, analytics, account, or server claims are contradicted by the binary.

## iOS / iPadOS App

Working metadata for the iOS/iPadOS app (`Apps/iOS`, bundle id
`com.boyugou.himarkdown`, shared with the native macOS app). Keep it accurate to the shipped build.

### Review Notes

Create a document in My Files, open an external Markdown file through Files, or send text to Hi Markdown through the share sheet. Math and diagram rendering runs on the device. Loading a remote image contacts its source. The main app shares its selected accent color with the share extension through the App Group.
