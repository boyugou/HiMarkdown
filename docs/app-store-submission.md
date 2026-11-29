# TestFlight and App Store distribution

The iPhone and iPad app uses one iOS build. The Mac uses its own bundle identifier and store package. Marketing copy, review notes and screenshot requirements live in [App Store metadata](../Packaging/AppStoreMetadata.md).

## Identifiers and versions

| Product | Bundle identifier | Minimum OS |
| --- | --- | --- |
| Mac editor | `com.boyugou.himarkdown` | macOS 15 |
| Mac extensions | `com.boyugou.himarkdown.QuickLookPreview`, `com.boyugou.himarkdown.QuickLookThumbnail` | macOS 15 |
| iPhone and iPad editor | `com.himarkdown.ios` | iOS / iPadOS 18 |
| Share extension | `com.himarkdown.ios.ShareExtension` | iOS / iPadOS 18 |

Use the existing identifiers when configuring the developer account and store records. Register `group.com.himarkdown.ios` for both mobile targets. Set the distribution team locally. Keep signing identities in Keychain and provisioning profiles outside the checkout.

For each upload, choose an unused build number in App Store Connect. Set the release version and build number in `Packaging/Info.plist`, `Apps/QuickLook/project.yml` and `project.yml`. Verify that the embedded extensions match their hosts.

## iPhone and iPad archive

Install Xcode and XcodeGen, sign in to the appropriate team in Xcode, and generate the project from the repository root.

```sh
xcodegen generate
open HiMarkdown.xcodeproj
```

Select the team for both the app and its share extension. Select the **HiMarkdown-iOS** scheme and **Any iOS Device**, then choose **Product → Archive**. In Organizer use **Validate App**, then **Distribute App → App Store Connect** when the build is ready for testers. The same uploaded build can later be selected for review.

To check the archive layout locally without contacting Apple, run:

```sh
xcodebuild -project HiMarkdown.xcodeproj -scheme HiMarkdown-iOS \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$PWD/dist/HiMarkdown-iOS.xcarchive" \
  CODE_SIGNING_ALLOWED=NO archive
```

Inspect the archived app, its embedded share extension, both privacy manifests, app icon and version keys. On a provisioned device, test opening and saving from Files and receiving a share with the app closed.

## Mac store package

Run the local checks and stage the universal Release app with its renderer resources, sandbox declarations and both Quick Look extensions.

```sh
./script/app_store_preflight.sh
DIST_DIR="$PWD/dist/store" ./script/package_app.sh --stage-app-store
```

Before uploading a store build, install the Mac App Store distribution and installer certificates and obtain matching App Store Connect provisioning profiles for its bundle identifiers. Embed each applicable profile at `Contents/embedded.provisionprofile` in its target. Sign nested bundles and extensions first, followed by the host, with the Mac App Store distribution identity. Use the host sandbox entitlements from `Packaging/HiMarkdown.entitlements`, sandbox the extensions, and include the application identifier, team and distribution entitlements authorized by each target's profile. Check the sealed app with `codesign --verify --deep --strict --all-architectures` and inspect each target's signed entitlements against its embedded profile.

```sh
productbuild --component "dist/store/Hi Markdown.app" /Applications \
  --sign "$INSTALLER_IDENTITY" "dist/store/Hi-Markdown.pkg"
pkgutil --check-signature "dist/store/Hi-Markdown.pkg"
```

Deliver the signed package with Transporter. The download offered on the website uses the separate [Developer ID distribution pipeline](distribution.md).

## Store information and beta testing

- Confirm the store record matches the binary's platform and identifier. Use the site's [privacy policy](https://boyugou.github.io/HiMarkdown/privacy.html), [support page](https://boyugou.github.io/HiMarkdown/support.html), and [marketing homepage](https://boyugou.github.io/HiMarkdown/).
- Check the privacy answers against the app and extension manifests. The mobile app reads local file metadata and shares one preference with the share extension through its App Group.
- Supply real screenshots from the candidate build, age rating, export compliance answers, review contact and beta test instructions in App Store Connect. Keep reviewer contact details and signing material private.
- Wait for processing, address validation messages, and assign the build to an internal TestFlight group. External testing may require Beta App Review. Store submission is a separate action in App Store Connect.

Apple documents [uploading builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/) and [testing a beta version](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/).
