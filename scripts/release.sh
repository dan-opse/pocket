#!/bin/bash
# Builds Pocket for other people and packs it as build/release/Pocket-<version>.dmg.
# Also writes build/release/appcast.xml, the update feed that installed copies of Pocket read.
# Upload both files to the same GitHub release. Nothing is published by this script.
#
# Usage: scripts/release.sh [release notes .md file, shown in the update window]
#
# Raise MARKETING_VERSION and CURRENT_PROJECT_VERSION in the project first.
# Updates are signed with the private key in your login keychain (account "pocket").
#
# With an Apple Developer account, set these two and macOS opens the app without a warning:
#   DEVELOPER_ID="Developer ID Application: Name (TEAMID)"
#   NOTARY_PROFILE=<name saved with: xcrun notarytool store-credentials>
# Without them the app is only signed locally, and people must allow it in System Settings once.

set -euo pipefail
cd "$(dirname "$0")/.."

NOTES="${1:-}"
[ -z "$NOTES" ] || [ -f "$NOTES" ] || { echo "No such release notes file: $NOTES"; exit 1; }
KEY_ACCOUNT=pocket
RELEASES=https://github.com/dan-opse/pocket/releases
OUT="$PWD/build/release"
APP="$OUT/Pocket.app"
STAGE="$OUT/dmg"
rm -rf "$OUT"
mkdir -p "$STAGE"

echo "==> Building for Apple silicon and Intel"
xcodebuild -project Pocket.xcodeproj -scheme Pocket -configuration Release \
    -derivedDataPath "$OUT/derived" -destination 'generic/platform=macOS' \
    ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build > "$OUT/build.log" 2>&1 \
    || { grep -E 'error:' "$OUT/build.log" | sort -u; echo "Build failed. Log: $OUT/build.log"; exit 1; }
ditto "$OUT/derived/Build/Products/Release/Pocket.app" "$APP"

VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
DMG="$OUT/Pocket-$VERSION.dmg"
FRAMEWORK="$APP/Contents/Resources/mediaremote-adapter/MediaRemoteAdapter.framework"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
SPARKLE_TOOLS="$OUT/derived/SourcePackages/artifacts/sparkle/Sparkle/bin"
BUILD=$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' "$APP/Contents/Info.plist")
FEED_URL="${FEED_URL:-$(/usr/libexec/PlistBuddy -c 'Print SUFeedURL' "$APP/Contents/Info.plist")}"
FEED="$OUT/feed/appcast.xml"

echo "==> Checking the update key and the live feed"
APP_KEY=$(/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' "$APP/Contents/Info.plist")
KEYCHAIN_KEY=$("$SPARKLE_TOOLS/generate_keys" --account "$KEY_ACCOUNT" -p) \
    || { echo "The update signing key is not in your keychain. See Releasing in the README."; exit 1; }
[ "$APP_KEY" = "$KEYCHAIN_KEY" ] || { echo "The signing key does not match SUPublicEDKey in Pocket-Info.plist"; exit 1; }
mkdir -p "$OUT/feed"
STATUS=$(curl -sSL -o "$FEED" -w '%{http_code}' "$FEED_URL")
case "$STATUS" in
    200)
        # Installed copies compare build numbers, so an old one would never be offered.
        NEWEST=$(grep -oE '<sparkle:version>[0-9]+' "$FEED" | grep -oE '[0-9]+$' | sort -n | tail -1)
        [ -n "$NEWEST" ] || { echo "Can't read the live feed: $FEED_URL"; exit 1; }
        [ "$BUILD" -gt "$NEWEST" ] || { echo "CURRENT_PROJECT_VERSION is $BUILD, but build $NEWEST is already out. Raise it."; exit 1; } ;;
    404) rm "$FEED"; echo "There is no live feed yet, so starting a new one" ;;
    *) echo "Could not read the live feed ($STATUS): $FEED_URL"; exit 1 ;;
esac

# Debug information names the folders it was built in. The full copy stays in derived/, for reading crash reports.
strip -S "$APP/Contents/MacOS/Pocket" 2>/dev/null

if [ -n "${DEVELOPER_ID:-}" ]; then
    echo "==> Signing as $DEVELOPER_ID"
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$FRAMEWORK"
    for part in XPCServices/Installer.xpc XPCServices/Downloader.xpc Autoupdate Updater.app; do
        codesign --force --options runtime --timestamp --preserve-metadata=entitlements \
            --sign "$DEVELOPER_ID" "$SPARKLE/Versions/B/$part"
    done
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$SPARKLE"
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
else
    echo "==> No DEVELOPER_ID, so signing locally only"
    codesign --force --sign - "$FRAMEWORK"
    codesign --force --sign - "$APP"
fi

echo "==> Checking"
codesign --verify --deep --strict "$APP"
for binary in "$APP/Contents/MacOS/Pocket" "$FRAMEWORK/MediaRemoteAdapter" "$SPARKLE/Sparkle" "$SPARKLE/Autoupdate"; do
    case "$(lipo -archs "$binary")" in *arm64*x86_64* | *x86_64*arm64*) ;; *) echo "Not for both kinds of Mac: $binary"; exit 1 ;; esac
done
for file in isle-LICENSE.txt Sparkle-LICENSE.txt mediaremote-adapter/mediaremote-adapter-LICENSE.txt pocket-hook.sh pocket-opencode.js; do
    [ -f "$APP/Contents/Resources/$file" ] || { echo "Missing from the app: $file"; exit 1; }
done
if grep -rqa "$HOME" "$APP"; then echo "The app contains your home folder's path"; exit 1; fi

echo "==> Packing"
ditto "$APP" "$STAGE/Pocket.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname Pocket -srcfolder "$STAGE" -format UDZO -ov "$DMG"

if [ -n "${DEVELOPER_ID:-}" ] && [ -n "${NOTARY_PROFILE:-}" ]; then
    echo "==> Asking Apple to check it, which can take a few minutes"
    codesign --timestamp --sign "$DEVELOPER_ID" "$DMG"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
fi

echo "==> Signing the update and adding it to the feed (allow keychain access if macOS asks)"
ln "$DMG" "$OUT/feed/"
[ -z "$NOTES" ] || cp "$NOTES" "$OUT/feed/Pocket-$VERSION.md"
"$SPARKLE_TOOLS/generate_appcast" --account "$KEY_ACCOUNT" --embed-release-notes --maximum-versions 0 \
    --download-url-prefix "$RELEASES/download/v$VERSION/" --link "$RELEASES" "$OUT/feed"
# Each Sparkle tool that reads the key can bring up a keychain prompt, so this only looks at the result.
SIGNATURE=$(xmllint --xpath "string(//item[*[local-name()='version']='$BUILD']/enclosure/@*[local-name()='edSignature'])" "$FEED")
[ -n "$SIGNATURE" ] || { echo "The feed has no signed entry for build $BUILD"; exit 1; }
grep -q '^edSignature: ' "$FEED" || { echo "The feed itself is not signed"; exit 1; }
cp "$FEED" "$OUT/appcast.xml"

(cd "$OUT" && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
echo "==> Done: $DMG"
echo "    Upload it with $OUT/appcast.xml to a GitHub release tagged v$VERSION."
