#!/bin/bash
# Builds Pocket for other people and packs it as build/release/Pocket-<version>.dmg.
#
# With an Apple Developer account, set these two and macOS opens the app without a warning:
#   DEVELOPER_ID="Developer ID Application: Name (TEAMID)"
#   NOTARY_PROFILE=<name saved with: xcrun notarytool store-credentials>
# Without them the app is only signed locally, and people must allow it in System Settings once.

set -euo pipefail
cd "$(dirname "$0")/.."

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

# Debug information names the folders it was built in. The full copy stays in derived/, for reading crash reports.
strip -S "$APP/Contents/MacOS/Pocket" 2>/dev/null

if [ -n "${DEVELOPER_ID:-}" ]; then
    echo "==> Signing as $DEVELOPER_ID"
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$FRAMEWORK"
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
else
    echo "==> No DEVELOPER_ID, so signing locally only"
    codesign --force --sign - "$FRAMEWORK"
    codesign --force --sign - "$APP"
fi

echo "==> Checking"
codesign --verify --deep --strict "$APP"
for binary in "$APP/Contents/MacOS/Pocket" "$FRAMEWORK/MediaRemoteAdapter"; do
    case "$(lipo -archs "$binary")" in *arm64*x86_64* | *x86_64*arm64*) ;; *) echo "Not for both kinds of Mac: $binary"; exit 1 ;; esac
done
for file in isle-LICENSE.txt mediaremote-adapter/mediaremote-adapter-LICENSE.txt pocket-hook.sh pocket-opencode.js; do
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

(cd "$OUT" && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
echo "==> Done: $DMG"
