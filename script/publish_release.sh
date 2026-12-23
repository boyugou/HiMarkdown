#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: NOTARY_PROFILE=<profile> ./script/publish_release.sh [--dry-run | --resume]

Publish the version in Packaging/Info.plist from a clean checkout of origin/main.
Use --dry-run to check prerequisites and show the notes. Use --resume to finish
an interrupted publication with the artifacts for the same commit.
USAGE
}

mode="${1:-}"
case "$#" in
  0) ;;
  1) case "$mode" in
       --dry-run|--resume) ;;
       -h|--help) usage; exit 0 ;;
       *) usage >&2; exit 64 ;;
     esac ;;
  *) usage >&2; exit 64 ;;
esac

fail() { printf 'error: %s\n' "$*" >&2; exit 1; }
log() { printf '\n==> %s\n' "$*" >&2; }
plist_value() { /usr/libexec/PlistBuddy -c "Print :$2" "$1"; }
sha256() { shasum -a 256 "$1" | awk '{print $1}'; }

cd "$(dirname "${BASH_SOURCE[0]}")/.."
root="$(pwd -P)"
repo="boyugou/HiMarkdown"
github_host="github.com"
gh_repo="$github_host/$repo"
repo_url="https://$gh_repo"
source="$(git rev-parse HEAD)"
version="$(plist_value Packaging/Info.plist CFBundleShortVersionString)"
build="$(plist_value Packaging/Info.plist CFBundleVersion)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]] || fail "Invalid release version or build number."
tag="v$version"
title="Hi Markdown $version"
work="$root/dist/releases/$tag"
versioned="Hi-Markdown-$version.dmg"
stable="Hi-Markdown.dmg"
checksum="$versioned.sha256"
tap="${HOMEBREW_TAP_REPO:-boyugou/homebrew-tap}"
cask="Casks/hi-markdown.rb"

check_source() {
  [[ -z "$(git status --porcelain)" ]] || fail "The working tree must be clean."
  local main
  main="$(git ls-remote --exit-code "$repo_url.git" refs/heads/main)" || fail "Could not read origin/main."
  [[ "${main%%$'\t'*}" == "$source" && "$(git rev-parse HEAD)" == "$source" ]] ||
    fail "The release commit must match origin/main."
}

remote_tag_source() {
  local refs
  refs="$(git ls-remote "$repo_url.git" "refs/tags/$tag" "refs/tags/$tag^{}")" || return 1
  # Annotated tags have a peeled commit as well as the tag object.
  awk -v ref="refs/tags/$tag" '$2 == ref { object = $1 } $2 == ref "^{}" { commit = $1 }
    END { print (commit == "" ? object : commit) }' <<< "$refs"
}

release_state() {
  gh api --hostname "$github_host" --paginate "repos/$repo/releases?per_page=100" --jq ".[] | select(.tag_name == \"$tag\") | .draft"
}

read_remote_state() {
  tag_source="$(remote_tag_source)" || fail "Could not read GitHub tags."
  existing_release="$(release_state)" || fail "Could not read GitHub releases."
  [[ -z "$tag_source" || "$tag_source" == "$source" ]] || fail "$tag points to another commit."
  [[ -z "$existing_release" || "$existing_release" == true || "$existing_release" == false ]] ||
    fail "More than one GitHub release uses $tag."
  [[ -z "$existing_release" || "$tag_source" == "$source" ]] || fail "The existing release has no verified tag."
}

log "Checking $tag ($build)"
origin="$(git remote get-url --push --all origin)"
case "$origin" in
  "git@$github_host:$repo" | "git@$github_host:$repo.git" | "ssh://git@$gh_repo" | "ssh://git@$gh_repo.git" | \
  "$repo_url" | "$repo_url.git") ;;
  *) fail "The origin push URL must point to github.com/$repo." ;;
esac
check_source
for manifest in project.yml Apps/QuickLook/project.yml; do
  manifest_version="$(sed -nE 's/^[[:space:]]+MARKETING_VERSION: "([^"]+)".*$/\1/p' "$manifest")"
  manifest_build="$(sed -nE 's/^[[:space:]]+CURRENT_PROJECT_VERSION: ([0-9]+).*$/\1/p' "$manifest")"
  [[ "$manifest_version" == "$version" && "$manifest_build" == "$build" ]] ||
    fail "$manifest does not match the version and build in Packaging/Info.plist."
done
heading="## [$version] - "
[[ "$(awk '/^## \[[0-9]/ {print; exit}' CHANGELOG.md)" == "$heading"* ]] ||
  fail "$version must be the newest numbered section in CHANGELOG.md."
notes="$(awk -v heading="$heading" 'index($0, heading) == 1 { found = 1; next }
  found && /^## / { exit } found { print }' CHANGELOG.md)"
[[ "$notes" =~ [^[:space:]] ]] || fail "The $version changelog section is empty."
python3 script/strings_check.py --every-language || fail "Translate every string before a release."

command -v gh >/dev/null || fail "Install GitHub CLI before publishing."
repo_access="$(gh repo view "$gh_repo" --json nameWithOwner,visibility,viewerPermission \
  --jq '[.nameWithOwner, .visibility, .viewerPermission] | @tsv')"
IFS=$'\t' read -r name visibility permission <<< "$repo_access"
[[ "$name" == "$repo" && "$visibility" == PUBLIC ]] || fail "The download repository must be public."
case "$permission" in
  ADMIN|MAINTAIN|WRITE) ;;
  *) fail "GitHub CLI needs write access to $repo." ;;
esac
case "$(gh repo view "$github_host/$tap" --json viewerPermission --jq .viewerPermission)" in
  ADMIN|MAINTAIN|WRITE) ;;
  *) fail "GitHub CLI needs write access to $tap." ;;
esac
# The tag and the tap are public. Keep the mailbox in the local Git configuration out of them.
account="$(gh api --hostname "$github_host" user --jq '[.name // .login, "\(.id)+\(.login)@users.noreply.github.com"] | @tsv')"
IFS=$'\t' read -r GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL <<< "$account"
[[ "$GIT_AUTHOR_EMAIL" == *@users.noreply.github.com ]] || fail "Could not read the GitHub account."
export GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

read_remote_state
for output_dir in "$root/dist" "$root/dist/releases" "$work"; do
  [[ ! -L "$output_dir" ]] || fail "The release directory must not be a symlink: $output_dir."
done
if [[ "$mode" == "--resume" ]]; then
  for artifact in "$work"/* "$work"/source-commit; do
    [[ ! -L "$artifact" ]] || fail "A saved release artifact must not be a symlink: $artifact."
  done
  [[ -f "$work/source-commit" && "$(cat "$work/source-commit")" == "$source" ]] ||
    fail "No local release for this commit to resume."
else
  [[ -z "$tag_source" && -z "$existing_release" ]] || fail "$tag already exists on GitHub."
  ! git show-ref --verify --quiet "refs/tags/$tag" || fail "$tag already exists locally."
  [[ ! -e "$work" ]] || fail "$work already exists. Use --resume for the same commit."
fi

if [[ "$mode" != "--resume" || ! -f "$work/$checksum" ]]; then
  : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to the notarytool keychain profile}"
  /usr/bin/xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null ||
    fail "Apple rejected the notarization profile."
fi
ci="$(gh run list --repo "$gh_repo" --workflow ci.yml --branch main --commit "$source" \
  --status success --limit 1 --json databaseId --jq '.[0].databaseId // empty')"
[[ -n "$ci" ]] || fail "The release commit needs a successful CI run."

if [[ "$mode" == "--dry-run" ]]; then
  printf 'Ready to publish %s from %s (CI %s).\n%s\n' "$tag" "$source" "$ci" "$notes"
  exit 0
fi

mkdir -p "$root/dist/releases"
lock="$root/dist/releases/.$tag.lock"
[[ ! -L "$lock" ]] || fail "The release lock must not be a symlink."
exec 9>>"$lock"
/usr/bin/lockf -t 0 -s 9 || fail "Another process is publishing $tag."
mount=""
scratch=""
cleanup() {
  if [[ -n "$mount" ]] && ! /usr/bin/hdiutil detach "$mount" >/dev/null 2>&1; then
    printf 'Could not detach %s. Leaving its mount point in place.\n' "$mount" >&2
  elif [[ -n "$scratch" ]]; then
    rm -rf "$scratch"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
scratch="$(mktemp -d)"
if [[ "$mode" != "--resume" ]]; then
  mkdir "$work"
  printf '%s\n' "$source" > "$work/source-commit"
fi
printf '%s\n\nDownload **Hi-Markdown.dmg** for Apple silicon Macs running macOS 15 or later.\n' "$notes" > "$scratch/notes.md"

check_source
read_remote_state
cd "$work"
if [[ -f "$checksum" ]]; then
  [[ "$(cat "$checksum")" == "$(shasum -a 256 "$versioned")" ]] || fail "The saved DMG does not match its checksum."
  cmp "$versioned" "$stable"
else
  [[ -z "$tag_source" ]] || fail "The tag is reserved. Restore the original verified assets to resume."
  log "Building and notarizing $tag"
  DIST_DIR="$work" BUILD_JOBS="${BUILD_JOBS:-1}" HIMARKDOWN_BUILD_COMMIT="$source" "$root/script/package_app.sh"
fi

log "Checking the disk image and the app inside it"
/usr/bin/hdiutil verify "$versioned" >/dev/null
/usr/bin/xcrun stapler validate "$versioned"
/usr/sbin/spctl --assess --type open --context context:primary-signature --verbose=4 "$versioned"
mkdir "$scratch/mount"
/usr/bin/hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$scratch/mount" "$versioned" >/dev/null
mount="$scratch/mount"
app="$mount/Hi Markdown.app"
[[ "$(plist_value "$app/Contents/Info.plist" CFBundleShortVersionString)" == "$version" &&
   "$(plist_value "$app/Contents/Info.plist" CFBundleVersion)" == "$build" &&
   "$(plist_value "$app/Contents/Info.plist" HiMarkdownBuildCommit)" == "$source" &&
   "$(plist_value "$app/Contents/Info.plist" CFBundleIdentifier)" == "com.boyugou.himarkdown" ]] ||
  fail "The mounted app does not match this release."
/usr/bin/codesign --verify --deep --strict "$app"
/usr/bin/xcrun stapler validate "$app"
/usr/sbin/spctl --assess --type execute --verbose=4 "$app"
/usr/bin/hdiutil detach "$mount" >/dev/null
mount=""
if [[ ! -f "$checksum" ]]; then
  cp -p "$versioned" "$stable"
  shasum -a 256 "$versioned" > "$checksum.tmp"
  mv "$checksum.tmp" "$checksum"
fi

check_source
read_remote_state
if [[ -z "$tag_source" ]]; then
  # A non-forced tag push reserves the version even across different checkouts.
  if git show-ref --verify --quiet "refs/tags/$tag"; then
    [[ "$mode" == "--resume" && "$(git rev-parse "refs/tags/$tag^{commit}")" == "$source" &&
       "$(git cat-file -t "refs/tags/$tag")" == tag ]] || fail "The local tag is different."
  else
    git tag -a "$tag" "$source" -m "$title"
  fi
  git push --no-follow-tags origin "refs/tags/$tag:refs/tags/$tag"
elif [[ "$mode" != "--resume" ]]; then
  fail "$tag was reserved while packaging. Use --resume to check the existing release."
fi
read_remote_state
[[ "$tag_source" == "$source" ]] || fail "The published tag must match the verified commit."

if [[ -z "$existing_release" ]]; then
  gh release create "$tag" --repo "$gh_repo" --verify-tag --target "$source" \
    --draft --title "$title" --notes-file "$scratch/notes.md"
fi

compare_assets() {
  local manifest digest name
  manifest="$(gh release view "$tag" --repo "$gh_repo" --json isDraft,assets \
    --jq '.isDraft, (.assets[] | [.name,.digest,.state] | @tsv)')"
  release_is_draft="${manifest%%$'\n'*}"
  [[ "$release_is_draft" == true || "$release_is_draft" == false ]] || fail "Could not read the publication state."
  manifest="$(sed '1d' <<< "$manifest")"
  while IFS=$'\t' read -r name _; do
    [[ -z "$name" || "$name" == "$versioned" || "$name" == "$checksum" || "$name" == "$stable" ]] ||
      fail "Unexpected asset $name on the release draft."
  done <<< "$manifest"
  missing=()
  for name in "$versioned" "$checksum" "$stable"; do
    digest="$(awk -F '\t' -v filename="$name" '$1 == filename { print $2 " " $3 }' <<< "$manifest")"
    if [[ -z "$digest" ]]; then
      missing+=("$name")
    else
      [[ "$digest" == "sha256:$(sha256 "$name") uploaded" ]] || fail "GitHub already has a different or unfinished asset named $name."
    fi
  done
}

missing=()
compare_assets
if [[ "$release_is_draft" == true ]]; then
  if (( ${#missing[@]} > 0 )); then
    gh release upload "$tag" --repo "$gh_repo" "${missing[@]}"
  fi
  compare_assets
  (( ${#missing[@]} == 0 )) || fail "GitHub is missing one or more release assets."
  check_source
  [[ "$(remote_tag_source)" == "$source" ]] || fail "The tag changed before publication."
  if [[ "$release_is_draft" == true ]]; then
    gh release edit "$tag" --repo "$gh_repo" --draft=false --latest
  fi
else
  (( ${#missing[@]} == 0 )) || fail "The published release is missing assets."
fi

log "Verifying public downloads"
download() {
  /usr/bin/curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --retry 4 --max-time 90 "$1" --output "$2"
}
for name in "$versioned" "$checksum" "$stable"; do
  download "$repo_url/releases/download/$tag/$name" "$scratch/$name"
  cmp "$name" "$scratch/$name"
done
(cd "$scratch" && shasum -a 256 -c "$checksum")
latest_url="$(/usr/bin/curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
  --retry 4 --max-time 90 "$repo_url/releases/latest" --output /dev/null --write-out '%{url_effective}')"
[[ "$latest_url" == "$repo_url/releases/tag/$tag" ]] || fail "$tag is not the public latest release."
download "$repo_url/releases/latest/download/$stable" "$scratch/latest.dmg"
cmp "$stable" "$scratch/latest.dmg"
[[ "$(remote_tag_source)" == "$source" ]] || fail "The public tag changed while verifying downloads."
printf 'Verified %s\n' "$repo_url/releases/tag/$tag"

log "Updating the Homebrew cask in $tap"
git clone --quiet --depth 1 "https://$github_host/$tap.git" "$scratch/tap"
sum="$(sha256 "$versioned")"
sed -i '' -E "s/^( *version )\"[^\"]+\"/\\1\"$version\"/; s/^( *sha256 )\"[0-9a-f]{64}\"/\\1\"$sum\"/" "$scratch/tap/$cask"
grep -qF "version \"$version\"" "$scratch/tap/$cask" && grep -qF "sha256 \"$sum\"" "$scratch/tap/$cask" ||
  fail "The cask did not take the new version and checksum."
if ! git -C "$scratch/tap" diff --quiet; then
  git -C "$scratch/tap" commit --quiet --message "Update Hi Markdown to $version" -- "$cask"
  git -C "$scratch/tap" -c credential.helper= -c credential.helper='!gh auth git-credential' push --quiet origin HEAD
fi
printf 'Release artifacts: %s\n' "$work"
