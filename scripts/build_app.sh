#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AI Usage"
EXEC_NAME="AIUsage"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
SCRATCH_DIR="/tmp/aiusage-release-build"
ICONSET_DIR="/tmp/AIUsage.iconset"

mkdir -p "$BUILD_DIR"

echo "1/4 Building release binary..."
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache \
SWIFT_MODULE_CACHE_PATH=/tmp/swift-module-cache \
TMPDIR=/tmp \
swift build -c release \
  --disable-sandbox \
  --package-path "$ROOT_DIR" \
  --scratch-path "$SCRATCH_DIR" \
  --cache-path /tmp/swiftpm-cache \
  --config-path /tmp/swiftpm-config \
  --security-path /tmp/swiftpm-security

BIN_PATH="$(find "$SCRATCH_DIR" -ipath "*/release/$EXEC_NAME" -type f -perm +111 | head -n 1)"
if [[ -z "$BIN_PATH" ]]; then
  echo "Error: Could not find built binary $EXEC_NAME in $SCRATCH_DIR"
  exit 1
fi

echo "2/4 Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$EXEC_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$EXEC_NAME"

echo "3/4 Generating macOS AppIcon.icns..."
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache \
SWIFT_MODULE_CACHE_PATH=/tmp/swift-module-cache \
TMPDIR=/tmp \
swift "$ROOT_DIR/scripts/generate_icon.swift" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>AI Usage</string>
    <key>CFBundleExecutable</key>
    <string>AIUsage</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.aiusage.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>AI Usage</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "4/4 Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Done! Built: $APP_BUNDLE"
