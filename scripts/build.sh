#!/bin/bash
# Builds Perch.app into ./build (ad-hoc signed). Usage: scripts/build.sh [--run]
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=build/Perch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Perch "$APP/Contents/MacOS/Perch"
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
echo "Built $APP (signed with: $SIGN_IDENTITY)"
if [[ "${1:-}" == "--run" ]]; then
    pkill -x Perch 2>/dev/null || true
    open "$APP"
fi
