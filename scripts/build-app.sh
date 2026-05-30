#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AutoCut"
BUILD_DIR="$ROOT/.build/release"
APP_DIR="$ROOT/dist/${APP_NAME}.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

echo "Building release binary..."
cd "$ROOT"
swift build -c release

echo "Packaging ${APP_NAME}.app..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

cp "$BUILD_DIR/AutoCut" "$MACOS/$APP_NAME"
cp "$ROOT/AutoCut/Resources/draft_template.json" "$RESOURCES/"
cp "$ROOT/AutoCut/Info.plist" "$CONTENTS/Info.plist"

echo "Done: $APP_DIR"
echo "Run with: open \"$APP_DIR\""
