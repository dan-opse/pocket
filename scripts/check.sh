#!/bin/bash
# Builds Pocket and shows only errors and warnings. Usage: scripts/check.sh [build folder]
cd "$(dirname "$0")/.." || exit 1
OUT="${1:-build}"; mkdir -p "$OUT"
xcodebuild -project Pocket.xcodeproj -scheme Pocket -configuration Debug \
    -derivedDataPath "$OUT" build > "$OUT/check.log" 2>&1
code=$?
grep -E '(error|warning):' "$OUT/check.log" | grep -v AppIntents | sort -u
[ $code = 0 ] && echo "Build OK" || { echo "Build FAILED. Log: $OUT/check.log"; tail -8 "$OUT/check.log"; }
exit $code
