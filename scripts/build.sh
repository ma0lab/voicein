#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$SCRIPT_DIR/.."
BUILD_DIR="$ROOT/.build/release"
APP_DIR="$ROOT/dist/VoiceIn.app"

echo "→ Building VoiceIn..."
cd "$ROOT"
swift build -c release --arch arm64

echo "→ Assembling app bundle..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$BUILD_DIR/VoiceIn" "$APP_DIR/Contents/MacOS/VoiceIn"
cp "$ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
chmod +x "$APP_DIR/Contents/MacOS/VoiceIn"

echo "→ Signing (ad-hoc)..."
codesign --force --deep --sign - "$APP_DIR"

echo "✓ Built: $APP_DIR"
