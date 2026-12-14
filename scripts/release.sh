#!/bin/bash
# Usage: scripts/release.sh <version>
# Builds the committed code in a clean copy and writes dist/: the disk image,
# the update zip and appcast.xml, signed with the key in your Keychain
# (or in the file named by ED_KEY_FILE).
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:?usage: scripts/release.sh <version>}"
repo="$PWD"
work="$(mktemp -d /tmp/tidepool-release.XXXXXX)"
trap 'rm -rf "$work"' EXIT
git clone -q "$repo" "$work/src"

plist="$work/src/Info.plist"
[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$plist")" = "$version" ] ||
  { echo "Info.plist is not version $version" >&2; exit 1; }
/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' "$plist" >/dev/null 2>&1 ||
  { echo "Info.plist has no SUPublicEDKey; see docs/development.md" >&2; exit 1; }

(cd "$work/src" && UNIVERSAL=1 bash scripts/bundle.sh)
app="$work/src/build/Tidepool.app"
if grep -rqaF -e "$HOME" "$app"; then echo "the app contains your home folder path" >&2; exit 1; fi

rm -rf "$repo/dist" && mkdir -p "$repo/dist" "$work/feed" "$work/dmg"
ditto -c -k --keepParent "$app" "$work/feed/Tidepool-$version.zip"
ditto "$app" "$work/dmg/Tidepool.app"
ln -s /Applications "$work/dmg/Applications"
hdiutil create -quiet -volname "Tidepool $version" -srcfolder "$work/dmg" -format UDZO "$repo/dist/Tidepool-$version.dmg"

"$work/src/.build/artifacts/sparkle/Sparkle/bin/generate_appcast" \
  --download-url-prefix "https://github.com/kangfarih/tidepool/releases/download/v$version/" \
  --maximum-versions 1 --maximum-deltas 0 ${ED_KEY_FILE:+--ed-key-file "$ED_KEY_FILE"} "$work/feed"
cp "$work/feed/Tidepool-$version.zip" "$work/feed/appcast.xml" "$repo/dist/"
ls -l "$repo/dist"
