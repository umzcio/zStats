#!/bin/bash
# Build a signed, notarized app and DMG locally. Never creates a GitHub release.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v create-dmg > /dev/null || { printf 'Install create-dmg first: brew install create-dmg\n' >&2; exit 1; }
# Only this team's certificate signs releases. To macOS, the same app from another team is a different app.
TEAM_ID="V2P99VF75Q"
ZSTATS_SIGNING_IDENTITY="$(security find-identity -v -p codesigning | sed -nE 's/^ *[0-9]+\) ([0-9A-F]{40}) "Developer ID Application: .*\('"$TEAM_ID"'\)"$/\1/p')"
[[ "$ZSTATS_SIGNING_IDENTITY" =~ ^[0-9A-F]{40}$ ]] || { printf 'Need exactly one Developer ID Application certificate from team %s in the keychain.\n' "$TEAM_ID" >&2; exit 1; }
export ZSTATS_SIGNING_IDENTITY
swift test --disable-sandbox
python3 scripts/test-release-config.py
python3 scripts/test-prepare-update.py
bash scripts/build-app.sh
APP="$PWD/dist/zStats.app"
bash scripts/notarize.sh "$APP"
spctl --assess --type execute "$APP"
bash scripts/make-dmg.sh
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")
DMG="$PWD/dist/zStats-$VERSION-$BUILD.dmg"
bash scripts/notarize.sh "$DMG"
spctl --assess --type open --context context:primary-signature "$DMG"
printf '\nReady: %s\nSigned and notarized. Nothing has been uploaded to GitHub.\n' "$DMG"
