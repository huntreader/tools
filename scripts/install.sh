#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC_APP="$ROOT_DIR/build/QuickNewFile.app"
DEST_DIR="${INSTALL_DIR:-$HOME/Applications}"
DEST_APP="$DEST_DIR/QuickNewFile.app"
EXT_ID="com.quicknewfile.app.finder-extension"

if [[ ! -d "$SRC_APP" ]]; then
    "$ROOT_DIR/scripts/build.sh"
fi

mkdir -p "$DEST_DIR"

echo "==> Stopping existing QuickNewFile processes (if any)..."
pkill -x QuickNewFile 2>/dev/null || true
pkill -x QuickNewFileExtension 2>/dev/null || true

echo "==> Installing to $DEST_APP..."
rm -rf "$DEST_APP"
cp -R "$SRC_APP" "$DEST_APP"
xattr -cr "$DEST_APP" 2>/dev/null || true

echo "==> Registering Finder Sync Extension with pluginkit..."
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREG" -u "$SRC_APP" 2>/dev/null || true
"$LSREG" -f "$DEST_APP"
pluginkit -e ignore -i "$EXT_ID" 2>/dev/null || true
pluginkit -a "$DEST_APP/Contents/PlugIns/QuickNewFileExtension.appex"
pluginkit -e use -i "$EXT_ID"

echo "==> Refreshing Finder Sync Extension process..."
pkill -x QuickNewFileExtension 2>/dev/null || true

echo "==> Launching QuickNewFile..."
open -g "$DEST_APP"

echo "==> Done! Right-click in Finder to see '新建文档 ▸'."
echo "If the menu does not appear immediately, check System Settings -> Privacy & Security -> Extensions -> Added Extensions -> QuickNewFile."
pluginkit -m -v -i "$EXT_ID" || true
