#!/bin/bash
# Builds build/OpenKind.app and build/Install OpenKind.app (which carries a
# copy of OpenKind.app as its payload).
#
#   OPENKIND_UNIVERSAL=1        build for Apple Silicon and Intel
#   OPENKIND_BUILD_NUMBER=N     CFBundleVersion (default: commit count)
#   OPENKIND_SIGN_IDENTITY=ID   codesign identity (default: ad-hoc "-")
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD_NUMBER="${OPENKIND_BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
UNIVERSAL="${OPENKIND_UNIVERSAL:-0}"
IDENTITY="${OPENKIND_SIGN_IDENTITY:--}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "VERSION must be X.Y.Z, found '$VERSION'" >&2
    exit 1
fi
if [[ ! "$BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
    echo "OPENKIND_BUILD_NUMBER must be numeric" >&2
    exit 1
fi
if [[ "$UNIVERSAL" != 0 && "$UNIVERSAL" != 1 ]]; then
    echo "OPENKIND_UNIVERSAL must be 0 or 1" >&2
    exit 1
fi

PRODUCTS=(OpenKind OpenKindInstaller)
BIN="$ROOT/build/bin"
rm -rf "$BIN"
mkdir -p "$BIN"
if [[ "$UNIVERSAL" == 1 ]]; then
    for ARCH in arm64 x86_64; do
        for PRODUCT in "${PRODUCTS[@]}"; do
            swift build -c release --triple "${ARCH}-apple-macosx14.0" --product "$PRODUCT"
        done
    done
    ARM="$(swift build -c release --triple arm64-apple-macosx14.0 --show-bin-path)"
    INTEL="$(swift build -c release --triple x86_64-apple-macosx14.0 --show-bin-path)"
    for PRODUCT in "${PRODUCTS[@]}"; do
        lipo -create "$ARM/$PRODUCT" "$INTEL/$PRODUCT" -output "$BIN/$PRODUCT"
    done
else
    for PRODUCT in "${PRODUCTS[@]}"; do
        swift build -c release --product "$PRODUCT"
    done
    NATIVE="$(swift build -c release --show-bin-path)"
    for PRODUCT in "${PRODUCTS[@]}"; do
        cp "$NATIVE/$PRODUCT" "$BIN/$PRODUCT"
    done
fi

sign() {
    if [[ "$IDENTITY" == "-" ]]; then
        codesign --force --deep --sign - "$1" >/dev/null
    else
        codesign --force --deep --options runtime --timestamp --sign "$IDENTITY" "$1" >/dev/null
    fi
    codesign --verify --deep --strict "$1"
}

# info_plist <path> <identifier> <name> <executable>
info_plist() {
    cat > "$1" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$4</string>
<key>CFBundleIdentifier</key><string>$2</string>
<key>CFBundleName</key><string>$3</string>
<key>CFBundleDisplayName</key><string>$3</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
    plutil -lint -s "$1"
}

APP="$ROOT/build/OpenKind.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/OpenKind" "$APP/Contents/MacOS/OpenKind"
cp "$ROOT/Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
info_plist "$APP/Contents/Info.plist" local.default-app-manager OpenKind OpenKind
sign "$APP"

INSTALLER="$ROOT/build/Install OpenKind.app"
rm -rf "$INSTALLER"
mkdir -p "$INSTALLER/Contents/MacOS" "$INSTALLER/Contents/Resources/Payload"
cp "$BIN/OpenKindInstaller" "$INSTALLER/Contents/MacOS/OpenKindInstaller"
cp "$ROOT/Assets/AppIcon.icns" "$INSTALLER/Contents/Resources/AppIcon.icns"
ditto "$APP" "$INSTALLER/Contents/Resources/Payload/OpenKind.app"
info_plist "$INSTALLER/Contents/Info.plist" local.default-app-manager.installer "Install OpenKind" OpenKindInstaller
sign "$INSTALLER"

printf 'Built OpenKind %s (%s): %s\n' "$VERSION" "$BUILD_NUMBER" "$APP"
printf 'Built installer: %s\n' "$INSTALLER"
