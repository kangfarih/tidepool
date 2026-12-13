#!/bin/bash
# Builds build/Tidepool.app. With ad-hoc signing (no SIGN_ID), Full Disk Access
# has to be granted again after each rebuild.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app=build/Tidepool.app
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
cp AppIcon.icns "$app/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/Tidepool" "$app/Contents/MacOS/Tidepool"
codesign --force -s "${SIGN_ID:--}" "$app"
echo "$app"
