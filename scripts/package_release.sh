#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-1.0.0}"
APP_NAME="AI Usage.app"
BUILD_APP="$ROOT_DIR/build/$APP_NAME"
DIST_DIR="$ROOT_DIR/dist"
DMG_STAGING="/tmp/aiusage-dmg-staging"
DMG_PATH="$DIST_DIR/AI-Usage-v${VERSION}-macOS.dmg"
ZIP_PATH="$DIST_DIR/AI-Usage-v${VERSION}-macOS.zip"

# 1. Build fresh release .app bundle
"$ROOT_DIR/scripts/build_app.sh"

mkdir -p "$DIST_DIR"
rm -f "$DMG_PATH" "$ZIP_PATH"

# 2. Create clean ZIP archive (preserves macOS bundle metadata & code signature)
echo "Creating ZIP archive: $ZIP_PATH..."
ditto -c -k --sequesterRsrc --keepParent "$BUILD_APP" "$ZIP_PATH"

# 3. Create drag-to-Applications DMG installer
echo "Creating DMG installer: $DMG_PATH..."
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"
cp -R "$BUILD_APP" "$DMG_STAGING/$APP_NAME"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
  -volname "AI Usage" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$DMG_STAGING"

echo "Release artifacts ready:"
ls -lh "$DMG_PATH" "$ZIP_PATH"
