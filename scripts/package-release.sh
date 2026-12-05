#!/bin/bash
# Packages the apps from build-app.sh into dist/:
#   OpenKind-<tag>-macOS-universal.dmg   "Install OpenKind" (used by the updater)
#   OpenKind-<tag>-macOS-universal.zip   OpenKind.app on its own
#   SHA256SUMS.txt
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
TAG="${1:?Usage: package-release.sh <vX.Y.Z[-pre] | dry-run>}"
if [[ ! "$TAG" =~ ^(v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?|dry-run)$ ]]; then
    echo "Invalid release tag" >&2
    exit 1
fi
APP="$ROOT/build/OpenKind.app"
INSTALLER="$ROOT/build/Install OpenKind.app"
[[ -d "$APP" && -d "$INSTALLER" ]] || { echo "Run scripts/build-app.sh first" >&2; exit 1; }
VERSION="$(tr -d '[:space:]' < VERSION)"
if [[ "$TAG" != dry-run ]]; then
    CORE="${TAG#v}"
    CORE="${CORE%%-*}"
    [[ "$CORE" == "$VERSION" ]] || { echo "Tag $TAG does not match VERSION $VERSION" >&2; exit 1; }
fi
[[ "$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")" == "$VERSION" ]]

rm -rf "$ROOT/dist"
mkdir -p "$ROOT/dist"
STAGING="$(mktemp -d "$ROOT/build/dmg-staging.XXXXXX")"
MOUNTPOINT="$(mktemp -d "$ROOT/build/dmg-verify.XXXXXX")"
MOUNTED=0
cleanup() {
    if [[ "$MOUNTED" == 1 ]]; then hdiutil detach -quiet "$MOUNTPOINT" || true; fi
    rm -rf "$STAGING"
    rmdir "$MOUNTPOINT" 2>/dev/null || true
}
trap cleanup EXIT

ARCHIVE="OpenKind-${TAG}-macOS-universal.zip"
DISK_IMAGE="OpenKind-${TAG}-macOS-universal.dmg"
ditto "$INSTALLER" "$STAGING/Install OpenKind.app"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ROOT/dist/$ARCHIVE"
hdiutil create -quiet -ov -volname "Install OpenKind" -srcfolder "$STAGING" -fs HFS+ -format UDZO "$ROOT/dist/$DISK_IMAGE"
hdiutil verify -quiet "$ROOT/dist/$DISK_IMAGE"

# Check the image the way the updater reads it.
hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$MOUNTPOINT" "$ROOT/dist/$DISK_IMAGE"
MOUNTED=1
MOUNTED_INSTALLER="$MOUNTPOINT/Install OpenKind.app"
PAYLOAD="$MOUNTED_INSTALLER/Contents/Resources/Payload/OpenKind.app"
[[ "$(plutil -extract CFBundleIdentifier raw "$MOUNTED_INSTALLER/Contents/Info.plist")" == local.default-app-manager.installer ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$PAYLOAD/Contents/Info.plist")" == local.default-app-manager ]]
[[ "$(plutil -extract CFBundleShortVersionString raw "$PAYLOAD/Contents/Info.plist")" == "$VERSION" ]]
codesign --verify --deep --strict "$MOUNTED_INSTALLER"
codesign --verify --deep --strict "$PAYLOAD"
hdiutil detach -quiet "$MOUNTPOINT"
MOUNTED=0

(cd "$ROOT/dist" && shasum -a 256 "$DISK_IMAGE" "$ARCHIVE" > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
printf 'Packaged: %s\n' "$ROOT/dist/$DISK_IMAGE"
