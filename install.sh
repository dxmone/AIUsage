#!/usr/bin/env bash
set -euo pipefail

# AI Usage macOS Installer
# Downloads the latest release from GitHub (or installs a local build if present) into /Applications.

REPO="dxmone/AIUsage"
APP_NAME="AI Usage.app"
INSTALL_DIR="/Applications"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "Installing AI Usage for macOS..."

# 1. If run from a local checkout that already has build/AI Usage.app, install directly
if [[ -d "$SCRIPT_DIR/build/$APP_NAME" ]]; then
  echo "Found local build at $SCRIPT_DIR/build/$APP_NAME"
  pkill -x AIUsage 2>/dev/null || true
  rm -rf "$INSTALL_DIR/$APP_NAME"
  cp -R "$SCRIPT_DIR/build/$APP_NAME" "$INSTALL_DIR/$APP_NAME"
  xattr -dr com.apple.quarantine "$INSTALL_DIR/$APP_NAME" 2>/dev/null || true
  echo "Installed to $INSTALL_DIR/$APP_NAME"
  open "$INSTALL_DIR/$APP_NAME"
  exit 0
fi

# 2. Otherwise download the latest .zip release from GitHub Releases
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

DOWNLOAD_URL="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" \
  | grep -Eo '"browser_download_url":[[:space:]]*"[^"]*\.zip"' \
  | head -n 1 \
  | sed -E 's/^"browser_download_url":[[:space:]]*"([^"]*)"$/\1/')"

if [[ -z "$DOWNLOAD_URL" ]]; then
  echo "Error: Could not find a release .zip asset at https://github.com/$REPO/releases"
  exit 1
fi

echo "Downloading $DOWNLOAD_URL..."
curl -fsSL -L "$DOWNLOAD_URL" -o "$TMP_DIR/AIUsage.zip"

echo "Extracting..."
ditto -xk "$TMP_DIR/AIUsage.zip" "$TMP_DIR/extracted"

SRC_APP="$(find "$TMP_DIR/extracted" -maxdepth 2 -name "$APP_NAME" -type d | head -n 1)"
if [[ -z "$SRC_APP" ]]; then
  echo "Error: $APP_NAME not found inside downloaded archive."
  exit 1
fi

pkill -x AIUsage 2>/dev/null || true
rm -rf "$INSTALL_DIR/$APP_NAME"
cp -R "$SRC_APP" "$INSTALL_DIR/$APP_NAME"
xattr -dr com.apple.quarantine "$INSTALL_DIR/$APP_NAME" 2>/dev/null || true

echo "Successfully installed $APP_NAME to $INSTALL_DIR!"
open "$INSTALL_DIR/$APP_NAME"
