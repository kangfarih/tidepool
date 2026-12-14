#!/bin/bash
# Builds build/Tidepool.app. With ad-hoc signing (no SIGN_ID), Full Disk Access
# has to be granted again after each rebuild. UNIVERSAL=1 builds for Intel too.
set -euo pipefail
cd "$(dirname "$0")/.."
flags=(-c release)
[ -n "${UNIVERSAL:-}" ] && flags+=(--arch arm64 --arch x86_64)
swift build "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)"
app=build/Tidepool.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp Info.plist "$app/Contents/Info.plist"
cp AppIcon.icns "$app/Contents/Resources/"
cp "$bin/Tidepool" "$app/Contents/MacOS/Tidepool"
ditto "$bin/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
strip -x -S "$app/Contents/MacOS/Tidepool"
install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/Tidepool"
# Inside out: each nested program before what contains it.
sparkle="$app/Contents/Frameworks/Sparkle.framework/Versions/B"
for part in "$sparkle"/XPCServices/*.xpc "$sparkle/Autoupdate" "$sparkle/Updater.app" "$app/Contents/Frameworks/Sparkle.framework" "$app"; do
  codesign --force -s "${SIGN_ID:--}" "$part"
done
codesign --verify --deep --strict "$app"
echo "$app"
