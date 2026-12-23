# /// script
# requires-python = ">=3.11"
# dependencies = ["PyJWT[crypto]>=2.8,<3"]
# ///
"""Follow an uploaded build through TestFlight and the App Store.

  uv run script/app_store_connect.py status
  uv run script/app_store_connect.py testflight    # notes, external groups, beta review
  uv run script/app_store_connect.py submit ios    # or macos: send the version to App Review

The version and build come from Packaging/Info.plist, the notes for testers from Packaging/WhatsNew,
the store listing in every language from Packaging/Listing, and the pictures from
docs/images/store-gallery. A language without pictures of its own shows the English ones.
ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH name the API key, as for script/testflight.sh.
"""

import hashlib
import http.client
import json
import os
import plistlib
import sys
import time
from pathlib import Path
from urllib.parse import urlsplit

import jwt
import store_listing
import strings_check

HOST = "api.appstoreconnect.apple.com"
BUNDLE_ID = "com.boyugou.himarkdown"
PLATFORMS = {"ios": "IOS", "macos": "MAC_OS"}
DISPLAYS = {
    "ios": {"iphone": "APP_IPHONE_61", "ipad": "APP_IPAD_PRO_3GEN_129"},
    "macos": {"mac": "APP_DESKTOP"},
}
SITE = "https://boyugou.github.io/HiMarkdown/"
# The states in which App Store Connect accepts changes to a listing.
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
ROOT = Path(__file__).resolve().parent.parent
GALLERY = ROOT / "docs/images/store-gallery"
INFO = plistlib.loads((ROOT / "Packaging/Info.plist").read_bytes())
VERSION, BUILD = INFO["CFBundleShortVersionString"], INFO["CFBundleVersion"]


class Refused(SystemExit):
    """Apple's answer to a request it did not carry out. Unless it is handled, it ends the script."""


def call(method: str, path: str, body: dict | None = None) -> dict:
    now = int(time.time())
    token = jwt.encode(
        {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 120, "aud": "appstoreconnect-v1"},
        Path(os.environ["ASC_KEY_PATH"]).expanduser().read_bytes(),
        algorithm="ES256",
        headers={"kid": os.environ["ASC_KEY_ID"]},
    )
    connection = http.client.HTTPSConnection(HOST, timeout=30)
    headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
    connection.request(method, path, body=json.dumps(body) if body else None, headers=headers)
    response = connection.getresponse()
    text = response.read()
    if response.status >= 300:
        raise Refused(f"HTTP {response.status} for {method} {path.split('?')[0]}: {text.decode()[:1000]}")
    return json.loads(text) if text else {}


def resource(kind: str, attributes: dict | None = None, *, id: str | None = None, **related: tuple[str, str]) -> dict:
    data: dict = {"type": kind}
    if id:
        data["id"] = id
    if attributes:
        data["attributes"] = attributes
    if related:
        data["relationships"] = {
            name: {"data": {"type": type_, "id": related_id}} for name, (type_, related_id) in related.items()
        }
    return {"data": data}


def tester_notes(platform: str, locale: str) -> str:
    return (ROOT / f"Packaging/WhatsNew/testflight.{platform}.{locale}.txt").read_text(encoding="utf-8").strip()


def app_id() -> str:
    return call("GET", f"/v1/apps?filter[bundleId]={BUNDLE_ID}")["data"][0]["id"]


def processed_build(app: str, platform: str) -> dict | None:
    """The build of this version, with its beta state, once Apple has processed it."""
    page = call(
        "GET",
        f"/v1/builds?filter[app]={app}&filter[version]={BUILD}&filter[preReleaseVersion.version]={VERSION}"
        f"&filter[preReleaseVersion.platform]={PLATFORMS[platform]}&include=buildBetaDetail",
    )
    if not page["data"]:
        return None
    build = page["data"][0]
    if build["attributes"]["processingState"] == "PROCESSING":
        return None
    if build["attributes"]["processingState"] != "VALID":
        sys.exit(f"{platform}: Apple rejected build {BUILD}: {build['attributes']['processingState']}")
    if not page.get("included"):
        return None  # The beta state follows a moment after the build.
    return {"id": build["id"], **page["included"][0]["attributes"]}


def status(app: str) -> None:
    for platform in PLATFORMS:
        build = processed_build(app, platform)
        state = f"{build['internalBuildState']}, {build['externalBuildState']}" if build else "not processed yet"
        print(f"{platform} {VERSION} ({BUILD}): {state}")
    for version in call("GET", f"/v1/apps/{app}/appStoreVersions?limit=6")["data"]:
        values = version["attributes"]
        print(f"store {values['platform']} {values['versionString']}: {values['appStoreState']}")


def set_localized(kind: str, parent: tuple[str, str, str], texts: dict[str, dict[str, str]]) -> None:
    name, parent_type, parent_id = parent
    existing = call("GET", f"/v1/{parent_type}/{parent_id}/{kind}?limit=200")["data"]
    ids = {item["attributes"]["locale"]: item["id"] for item in existing}
    for locale, attributes in texts.items():
        if locale in ids:
            call("PATCH", f"/v1/{kind}/{ids[locale]}", resource(kind, attributes, id=ids[locale]))
        else:
            body = resource(kind, {"locale": locale, **attributes}, **{name: (parent_type, parent_id)})
            call("POST", f"/v1/{kind}", body)


def set_listing(app: str, platform: str, version: str, listings: dict[str, dict]) -> None:
    """The name and subtitle belong to the app, everything else to one version of one platform."""
    for info in call("GET", f"/v1/apps/{app}/appInfos")["data"]:
        # The other platform may already be in review with the same subtitles.
        if info["attributes"]["state"] in EDITABLE:
            texts = {
                locale: {
                    "name": "Hi Markdown",
                    "subtitle": listing["subtitle"],
                    "privacyPolicyUrl": f"{SITE}privacy.html",
                }
                for locale, listing in listings.items()
            }
            set_localized("appInfoLocalizations", ("appInfo", "appInfos", info["id"]), texts)
    texts = {
        locale: {
            "description": listing["description"][platform],
            "keywords": listing["keywords"],
            "promotionalText": listing["promotionalText"],
            "whatsNew": listing["whatsNew"][platform],
            "marketingUrl": SITE,
            "supportUrl": f"{SITE}support.html",
        }
        for locale, listing in listings.items()
    }
    set_localized("appStoreVersionLocalizations", ("appStoreVersion", "appStoreVersions", version), texts)


def upload(operation: dict, content: bytes) -> None:
    url = urlsplit(operation["url"])
    connection = http.client.HTTPSConnection(url.netloc, timeout=120)
    part = content[operation["offset"] : operation["offset"] + operation["length"]]
    headers = {header["name"]: header["value"] for header in operation["requestHeaders"]}
    connection.request(operation["method"], f"{url.path}?{url.query}", body=part, headers=headers)
    response = connection.getresponse()
    if response.status >= 300:
        sys.exit(f"HTTP {response.status} while uploading a picture: {response.read().decode()[:500]}")


def set_pictures(display: str, localization: str, files: list[Path]) -> None:
    """Replace the pictures of one language and device, unless they are the same already."""
    path = f"/v1/appStoreVersionLocalizations/{localization}/appScreenshotSets"
    sets = {item["attributes"]["screenshotDisplayType"]: item["id"] for item in call("GET", f"{path}?limit=50")["data"]}
    if display not in sets:
        parent = ("appStoreVersionLocalizations", localization)
        body = resource("appScreenshotSets", {"screenshotDisplayType": display}, appStoreVersionLocalization=parent)
        sets[display] = call("POST", "/v1/appScreenshotSets", body)["data"]["id"]
    pictures = f"/v1/appScreenshotSets/{sets[display]}/appScreenshots"
    existing = call("GET", f"{pictures}?limit=50")["data"]
    checksums = [hashlib.md5(file.read_bytes()).hexdigest() for file in files]
    if [picture["attributes"]["sourceFileChecksum"] for picture in existing] == checksums:
        return
    for picture in existing:
        call("DELETE", f"/v1/appScreenshots/{picture['id']}")
    for file, checksum in zip(files, checksums):
        content = file.read_bytes()
        attributes = {"fileName": file.name, "fileSize": len(content)}
        body = resource("appScreenshots", attributes, appScreenshotSet=("appScreenshotSets", sets[display]))
        picture = call("POST", "/v1/appScreenshots", body)["data"]
        for operation in picture["attributes"]["uploadOperations"]:
            upload(operation, content)
        done = {"uploaded": True, "sourceFileChecksum": checksum}
        call("PATCH", f"/v1/appScreenshots/{picture['id']}", resource("appScreenshots", done, id=picture["id"]))
    # A version cannot be submitted while Apple still processes its pictures.
    for _ in range(60):
        states = [picture["attributes"]["assetDeliveryState"]["state"] for picture in call("GET", pictures)["data"]]
        if "FAILED" in states:
            sys.exit(f"Apple refused a picture of {files[0].parent}: {states}")
        if states == ["COMPLETE"] * len(files):
            return
        time.sleep(5)
    sys.exit(f"Apple has not finished processing the pictures of {files[0].parent}. Run this again later.")


def set_gallery(platform: str, version: str) -> None:
    localizations = call("GET", f"/v1/appStoreVersions/{version}/appStoreVersionLocalizations?limit=200")["data"]
    ids = {item["attributes"]["locale"]: item["id"] for item in localizations}
    for language in sorted(folder for folder in GALLERY.iterdir() if folder.is_dir()):
        for device, display in DISPLAYS[platform].items():
            files = sorted((language / device).glob("*.jpg"))
            if not files:
                sys.exit(f"No pictures in {language / device}")
            set_pictures(display, ids[language.name], files)


def testflight(app: str) -> None:
    groups = [
        group
        for group in call("GET", f"/v1/apps/{app}/betaGroups")["data"]
        if not group["attributes"]["isInternalGroup"]
    ]
    for platform in PLATFORMS:
        build = processed_build(app, platform)
        if not build:
            print(f"{platform}: Apple has not finished processing build {BUILD}. Run this again later.")
            continue
        texts = {locale: {"whatsNew": tester_notes(platform, locale)} for locale in ("en-US", "zh-Hans")}
        set_localized("betaBuildLocalizations", ("build", "builds", build["id"]), texts)
        for group in groups:
            members = {"data": [{"type": "builds", "id": build["id"]}]}
            call("POST", f"/v1/betaGroups/{group['id']}/relationships/builds", members)
        if groups and build["externalBuildState"] == "READY_FOR_BETA_SUBMISSION":
            submission = resource("betaAppReviewSubmissions", build=("builds", build["id"]))
            try:
                call("POST", "/v1/betaAppReviewSubmissions", submission)
            except Refused as refused:
                if "SUBMISSION_LIMIT_REACHED" not in str(refused):
                    raise
                print(f"{platform}: notes set, but Apple takes no more beta reviews today. Run this again tomorrow.")
                continue
        print(f"{platform}: notes set, in {len(groups)} external group(s), submitted for beta review")


def submit(app: str, platform: str) -> None:
    if untranslated := strings_check.check(every_language=True):
        sys.exit("\n".join(untranslated))
    listings = store_listing.every_listing()
    build = processed_build(app, platform)
    if not build:
        sys.exit(f"{platform}: Apple has not finished processing build {BUILD}.")
    query = f"filter[platform]={PLATFORMS[platform]}&filter[versionString]={VERSION}"
    versions = call("GET", f"/v1/apps/{app}/appStoreVersions?{query}")["data"]
    if versions:
        version = versions[0]
        if version["attributes"]["appStoreState"] not in EDITABLE:
            sys.exit(f"{platform} {VERSION} is already {version['attributes']['appStoreState']}")
    else:
        attributes = {"platform": PLATFORMS[platform], "versionString": VERSION, "releaseType": "AFTER_APPROVAL"}
        version = call("POST", "/v1/appStoreVersions", resource("appStoreVersions", attributes, app=("apps", app)))["data"]
    path = f"/v1/appStoreVersions/{version['id']}"
    call("PATCH", f"{path}/relationships/build", {"data": {"type": "builds", "id": build["id"]}})

    set_listing(app, platform, version["id"], listings)
    set_gallery(platform, version["id"])

    # Automatic updates reach everyone over seven days, so a fault can be stopped.
    if not call("GET", f"{path}/appStoreVersionPhasedRelease").get("data"):
        phased = resource(
            "appStoreVersionPhasedReleases",
            {"phasedReleaseState": "INACTIVE"},
            appStoreVersion=("appStoreVersions", version["id"]),
        )
        call("POST", "/v1/appStoreVersionPhasedReleases", phased)

    review = call(
        "POST",
        "/v1/reviewSubmissions",
        resource("reviewSubmissions", {"platform": PLATFORMS[platform]}, app=("apps", app)),
    )["data"]
    item = resource(
        "reviewSubmissionItems",
        reviewSubmission=("reviewSubmissions", review["id"]),
        appStoreVersion=("appStoreVersions", version["id"]),
    )
    call("POST", "/v1/reviewSubmissionItems", item)
    sent = resource("reviewSubmissions", {"submitted": True}, id=review["id"])
    state = call("PATCH", f"/v1/reviewSubmissions/{review['id']}", sent)["data"]["attributes"]["state"]
    print(f"{platform} {VERSION} ({BUILD}): {state}")


def main() -> None:
    match sys.argv[1:]:
        case ["status"]:
            status(app_id())
        case ["testflight"]:
            testflight(app_id())
        case ["submit", platform] if platform in PLATFORMS:
            submit(app_id(), platform)
        case _:
            sys.exit(__doc__)


if __name__ == "__main__":
    main()
