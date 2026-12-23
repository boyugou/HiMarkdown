# TestFlight and App Store distribution

The iPhone and iPad app uses one iOS build. The native Mac app shares the same App Store Connect record and uses its own signed installer package. Marketing copy, review notes and screenshot requirements live in [App Store metadata](../Packaging/AppStoreMetadata.md).

## Identifiers and versions

| Product | Bundle identifier | Minimum OS |
| --- | --- | --- |
| Mac editor | `com.boyugou.himarkdown` | macOS 15 |
| Mac extensions | `com.boyugou.himarkdown.QuickLookPreview`, `com.boyugou.himarkdown.QuickLookThumbnail` | macOS 15 |
| iPhone and iPad editor | `com.boyugou.himarkdown` | iOS / iPadOS 18 |
| Share extension | `com.boyugou.himarkdown.ShareExtension` | iOS / iPadOS 18 |

The mobile app and share extension both use the registered App Group `group.com.himarkdown.ios`. Set the distribution team locally. Keep signing identities in Keychain and provisioning profiles in a private directory.

For each upload, choose an unused build number in App Store Connect. Set the release version and build number in `Packaging/Info.plist`, `Apps/QuickLook/project.yml` and `project.yml`. Verify that the embedded extensions match their hosts.

## Distribute a TestFlight build

The iOS and native macOS builds share the [Hi Markdown TestFlight record](https://appstoreconnect.apple.com/apps/6840929017/testflight). The **Hi Markdown Internal** group automatically receives processed builds from both platforms. Manage its membership in App Store Connect. Each tester accepts the initial invitation and controls automatic installation in TestFlight on their devices.

Use a Mac with Xcode and XcodeGen. In the shell, set `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_KEY_PATH` for an App Store Connect key with upload access. Supply credentials privately. Increment the build number before a new upload.

- For iPhone and iPad, set `APPLE_TEAM_ID`. Xcode automatically manages distribution signing for the app and its embedded share extension.
- For Mac, install the Apple Distribution and Mac Installer Distribution identities in Keychain. Set `MAS_APP_SIGN_IDENTITY` and `MAS_INSTALLER_SIGN_IDENTITY` to the corresponding signing names or fingerprints. Place the three matching Mac App Store profiles in `dist/testflight/profiles/`, or set `MAC_PROFILE_DIR` to another directory. Name them `Mac.provisionprofile`, `QuickLookPreview.provisionprofile`, and `QuickLookThumbnail.provisionprofile`.

From the release checkout, run each platform separately.

```sh
./script/testflight.sh ios upload
./script/testflight.sh macos upload
```

Each command exports a signed package under `dist/testflight/`, validates it with Apple, and uploads it. Use `export` in place of `upload` to produce the signed package locally. The Mac command signs the two Quick Look extensions and the arm64 app, then signs and verifies the installer package. The public website distributes the separately [notarized DMG](distribution.md).

After uploading, check that each platform shows **Testing**, the build is available to the internal group, and the intended testers show **Invited**, **Accepted**, or **Installed**. A successful upload alone only confirms delivery to Apple.

Write what testers should try in [`Packaging/WhatsNew`](../Packaging/WhatsNew), and the store page with what is new in [`Packaging/Listing`](../Packaging/Listing). `submit` sends the page in every language and stops when a translation is missing or older than the English text. It also stops when a string of the apps has no translation; `python3 script/strings_check.py --every-language` lists them. With the same `ASC_` variables, the following commands show the state of the build, give it to the external testers with its notes, and send each platform to App Review. An approved version goes on sale by itself, and automatic updates reach everyone over seven days. Apple can take from a few minutes to more than an hour to process an upload.

```sh
uv run script/app_store_connect.py status
uv run script/app_store_connect.py testflight
uv run script/app_store_connect.py submit ios
uv run script/app_store_connect.py submit macos
```

## Store information and beta testing

- Confirm the store record matches the binary's platform and identifier. Use the site's [privacy policy](https://boyugou.github.io/HiMarkdown/privacy.html), [support page](https://boyugou.github.io/HiMarkdown/support.html), and [marketing homepage](https://boyugou.github.io/HiMarkdown/).
- Check the privacy answers against the app and extension manifests. The mobile app reads local file metadata and shares one preference with the share extension through its App Group.
- Supply real screenshots from the candidate build, age rating, export compliance answers, review contact and beta test instructions in App Store Connect. Keep reviewer contact details and signing material private.
- External testing may require Beta App Review. For a public release, select the eligible build for its platform and submit the App Store version for review.

Apple documents [uploading builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/) and [testing a beta version](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/).
