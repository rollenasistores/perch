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
codesign --force --sign - "$APP"
ZIP="build/Perch-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Built $ZIP"
shasum -a 256 "$ZIP"
