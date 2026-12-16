#!/bin/bash
# Writes the Chrome Web Store upload of the browser extension: mac/ChromeExtension without its tests, and with no
# "key" in manifest.json, because the store refuses one and gives the extension an id of its own.
# Usage: scripts/webstore-zip.sh [output-folder]. See docs/WEBSTORE.md.
set -euo pipefail

cd "$(dirname "$0")/.."
SRC=ChromeExtension
OUT="${1:-build/webstore}"
VERSION=$(sed -n 's/^ *"version": *"\([0-9.]*\)".*/\1/p' "$SRC/manifest.json")
if [ -z "$VERSION" ]; then
    echo "No version in $SRC/manifest.json" >&2
    exit 1
fi

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$SRC/." "$STAGE/"
find "$STAGE" \( -name '*.test.js' -o -name '.DS_Store' \) -delete
# The key is on a line of its own, followed by more entries, so the JSON stays valid without it.
grep -v '^ *"key":' "$SRC/manifest.json" >"$STAGE/manifest.json"
if grep -q '"key"' "$STAGE/manifest.json"; then
    echo "manifest.json still has a key" >&2
    exit 1
fi

mkdir -p "$OUT"
ZIP="$(cd "$OUT" && pwd)/OmanAI-extension-$VERSION.zip"
rm -f "$ZIP"
(cd "$STAGE" && zip -q -r -X "$ZIP" .)
echo "$ZIP"
