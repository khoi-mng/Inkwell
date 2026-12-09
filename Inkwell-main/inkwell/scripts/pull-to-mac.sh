#!/usr/bin/env bash
#
# Run this ON THE MAC.
#
# Copies the OneDrive folder into ~/Developer/inkwell and regenerates the
# Xcode project. Building directly inside OneDrive breaks Xcode (file
# coordination), so the build copy always lives in ~/Developer.
#
# Usage:
#   bash pull-to-mac.sh
#   bash pull-to-mac.sh "/path/to/inkwell"

set -euo pipefail

SRC="${1:-}"

if [ -z "$SRC" ]; then
    for root in "$HOME/Library/CloudStorage"/*OneDrive* "$HOME"/OneDrive*; do
        [ -d "$root" ] || continue
        SRC="$(find "$root" -maxdepth 5 -type d -name inkwell -print -quit 2>/dev/null || true)"
        [ -n "$SRC" ] && break
    done
fi

if [ -z "$SRC" ] || [ ! -d "$SRC" ]; then
    echo "Could not find the OneDrive copy of inkwell."
    echo "Make sure OneDrive is signed in on this Mac, or pass the path:"
    echo "  bash pull-to-mac.sh \"/path/to/inkwell\""
    exit 1
fi

DEST="$HOME/Developer/inkwell"
mkdir -p "$DEST"

echo "Source: $SRC"
echo "Build:  $DEST"

rsync -a --delete \
    --exclude 'build/' \
    --exclude 'DerivedData/' \
    --exclude '*.xcodeproj' \
    --exclude 'xcuserdata/' \
    --exclude '.git/' \
    "$SRC/" "$DEST/"

cd "$DEST"

if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate
    echo
    echo "Done. Open: $DEST/Inkwell.xcodeproj"
else
    echo
    echo "XcodeGen is not installed. Run:"
    echo "  brew install xcodegen"
    echo "then: xcodegen generate"
fi
