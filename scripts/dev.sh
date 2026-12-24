#!/bin/bash
# Rebuilds and reopens Pocket each time you save a file. Press Ctrl+C to stop.
# If a build fails, it prints the errors and leaves the last working app open.

cd "$(dirname "$0")/.." || exit 1

BUILD_DIR="$PWD/build"
APP="$BUILD_DIR/Build/Products/Debug/Pocket.app"
LOG="$BUILD_DIR/dev.log"
mkdir -p "$BUILD_DIR"

# One value that changes when any source file is saved, added or removed.
fingerprint() {
    find Pocket Pocket.xcodeproj Pocket-Info.plist -type f -not -path '*/xcuserdata/*' \
        -exec stat -f '%Fm %N' {} + | sort | shasum
}

# Closes only the copy this script opened, not one started from Xcode.
stop_app() {
    pkill -f "$APP/Contents/MacOS/Pocket"
    while pgrep -qf "$APP/Contents/MacOS/Pocket"; do sleep 0.1; done
}

build_and_open() {
    echo "Building..."
    if xcodebuild -project Pocket.xcodeproj -scheme Pocket -configuration Debug \
        -derivedDataPath "$BUILD_DIR" build > "$LOG" 2>&1; then
        stop_app
        open -n -g "$APP"
        echo "Pocket is running ($(date +%H:%M:%S)). Waiting for changes."
    else
        grep -E 'error:' "$LOG" | sort -u || tail -20 "$LOG"
        echo "Build failed. Full log: $LOG"
    fi
}

trap 'stop_app; exit 0' INT TERM

last=""
while true; do
    now="$(fingerprint)"
    if [ "$now" != "$last" ]; then
        last="$now"
        build_and_open
    fi
    sleep 1
done
