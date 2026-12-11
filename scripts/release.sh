#!/bin/bash
# Builds a universal Perch.app (Apple Silicon and Intel) and zips it for a GitHub release.
# Usage: scripts/release.sh   ->  build/Perch-<version>.zip
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
swift build -c release --arch arm64
swift build -c release --arch x86_64
APP=build/Perch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create .build/arm64-apple-macosx/release/Perch .build/x86_64-apple-macosx/release/Perch \
    -output "$APP/Contents/MacOS/Perch"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/Perch.icns "$APP/Contents/Resources/Perch.icns"
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1 || true)"
    SIGN_IDENTITY="${SIGN_IDENTITY:--}"
fi
if [[ "$SIGN_IDENTITY" != "-" ]]; then
    codesign --force --options runtime --timestamp --entitlements Resources/Perch.entitlements --sign "$SIGN_IDENTITY" "$APP"
else
    codesign --force --entitlements Resources/Perch.entitlements --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"

ZIP="build/Perch-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

NOTARY_PROFILE="${NOTARY_PROFILE:-rackside-notary}"
if [[ -z "${SKIP_NOTARIZE:-}" && "$SIGN_IDENTITY" != "-" ]]; then
    echo "Notarizing Perch.app..."
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
fi

echo "Built $ZIP"
shasum -a 256 "$ZIP"
