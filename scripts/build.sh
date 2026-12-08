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
codesign --force --sign - "$APP"
echo "Built $APP"
if [[ "${1:-}" == "--run" ]]; then
    pkill -x Perch 2>/dev/null || true
    open "$APP"
fi
