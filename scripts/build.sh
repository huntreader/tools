#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/QuickNewFile.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APPEX_BUNDLE="$APP_CONTENTS/PlugIns/QuickNewFileExtension.appex"
APPEX_CONTENTS="$APPEX_BUNDLE/Contents"

SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX14.sdk"
if [[ ! -d "$SDK_PATH" ]]; then
    SDK_PATH="$(xcrun --show-sdk-path)"
fi

TARGET_ARCH="arm64-apple-macosx14.0"
COMMON_CFLAGS=(-fobjc-arc -Os -Wall -Wextra -Wno-unused-parameter -target "$TARGET_ARCH" -isysroot "$SDK_PATH" -Wl,-dead_strip)

echo "==> Cleaning previous build..."
rm -rf "$BUILD_DIR"
mkdir -p "$APP_CONTENTS/MacOS" "$APP_CONTENTS/Resources/Templates" "$APP_CONTENTS/PlugIns"
mkdir -p "$APPEX_CONTENTS/MacOS" "$APPEX_CONTENTS/Resources"

echo "==> Generating minimal templates..."
python3 "$ROOT_DIR/scripts/generate_templates.py"
cp -R "$ROOT_DIR/Resources/Templates/"* "$APP_CONTENTS/Resources/Templates/"
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_CONTENTS/Resources/AppIcon.icns"
fi
if [[ -f "$ROOT_DIR/Resources/MenuIcon.png" ]]; then
    cp "$ROOT_DIR/Resources/MenuIcon.png" "$APPEX_CONTENTS/Resources/MenuIcon.png"
fi
if [[ -f "$ROOT_DIR/Resources/MenuIcon@2x.png" ]]; then
    cp "$ROOT_DIR/Resources/MenuIcon@2x.png" "$APPEX_CONTENTS/Resources/MenuIcon@2x.png"
fi

echo "==> Compiling QuickNewFile.app (Host Helper)..."
clang "${COMMON_CFLAGS[@]}" \
    -framework Cocoa \
    -framework Foundation \
    -framework ApplicationServices \
    "$ROOT_DIR/Sources/Shared/QNFTemplateCatalog.m" \
    "$ROOT_DIR/Sources/App/QNFFileCreator.m" \
    "$ROOT_DIR/Sources/App/AppDelegate.m" \
    "$ROOT_DIR/Sources/App/main.m" \
    -o "$APP_CONTENTS/MacOS/QuickNewFile"

cp "$ROOT_DIR/Resources/Info-App.plist" "$APP_CONTENTS/Info.plist"
printf "APPL????" > "$APP_CONTENTS/PkgInfo"

echo "==> Compiling QuickNewFileExtension.appex (Finder Sync Extension)..."
clang "${COMMON_CFLAGS[@]}" \
    -framework Cocoa \
    -framework Foundation \
    -framework FinderSync \
    -framework UniformTypeIdentifiers \
    -Wl,-e,_NSExtensionMain \
    "$ROOT_DIR/Sources/Shared/QNFTemplateCatalog.m" \
    "$ROOT_DIR/Sources/Extension/FinderSync.m" \
    -o "$APPEX_CONTENTS/MacOS/QuickNewFileExtension"

cp "$ROOT_DIR/Resources/Info-Extension.plist" "$APPEX_CONTENTS/Info.plist"

echo "==> Stripping and ad-hoc code signing..."
strip -x "$APP_CONTENTS/MacOS/QuickNewFile"
strip -x "$APPEX_CONTENTS/MacOS/QuickNewFileExtension"

codesign --force --sign - --entitlements "$ROOT_DIR/Resources/Extension.entitlements" "$APPEX_BUNDLE"
codesign --force --sign - "$APP_BUNDLE"

echo "==> Build succeeded: $APP_BUNDLE"
du -sh "$APP_BUNDLE"
