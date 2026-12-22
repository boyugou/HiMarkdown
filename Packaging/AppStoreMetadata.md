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

The gallery exists in English and Simplified Chinese. The store shows the
English one in every other language. The first card shows the editing surface in
use and explains the app alone. Each later card shows one more reason to choose
it. Headings and frames sit outside the real captures.

| Card | Mac | iPhone | iPad |
| --- | --- | --- | --- |
| Edit the formatted page: a table cell while typing | 1 | 1 | 1 |
| Jump to any heading: the outline | 2 | 2 | 2 |
| Math and diagrams right on the page, in dark | 3 | 3 | 3 |
| Switch to the Markdown source | 4 | | |

[One command](../script/store_gallery.sh) makes all of it again:

```sh
script/store_gallery.sh IPHONE_SIMULATOR_ID IPAD_SIMULATOR_ID
```

It needs an iPhone simulator with a 1206 by 2622 pixel screen and an iPad mini
simulator. The large text of the iPad mini stays readable in search results. The
Mac window is drawn offscreen by `StoreGalleryCaptureTests`, and
`StoreGalleryUITests` takes the pictures on the simulators, both from the sample
documents and headings in [Packaging/Gallery](Gallery). The colors and the
layout are in [the gallery renderer](../script/render_store_gallery.py).

To add a language, add its headings and sample documents there, and a test
method in `StoreGalleryUITests`. The result goes to
[docs/images/store-gallery](../docs/images/store-gallery), and
`script/app_store_connect.py submit` uploads it with the listing. App Store
Connect locks screenshots while an update is waiting for review.

The current pictures were made from 0.1.46 on an iPhone 18 Pro and an iPad mini
with iOS 27.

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
