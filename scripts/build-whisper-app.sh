#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
PRODUCT="AutoCutWhisperService"
APP_NAME="AutoCut Whisper"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

echo "Building $PRODUCT ($CONFIG)…"
swift build -c "$CONFIG" --product "$PRODUCT"

BIN="$ROOT/.build/arm64-apple-macosx/$CONFIG/$PRODUCT"
if [[ ! -f "$BIN" ]]; then
  BIN="$ROOT/.build/$CONFIG/$PRODUCT"
fi
if [[ ! -f "$BIN" ]]; then
  echo "找不到构建产物：$PRODUCT" >&2
  exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/$PRODUCT"
cp "$ROOT/AutoCutWhisperService/Info.plist" "$APP/Contents/Info.plist"

if [[ -d "$ROOT/Resources/WhisperModels/models" ]]; then
  echo "复制离线模型到 App 包…"
  rsync -a "$ROOT/Resources/WhisperModels/" "$APP/Contents/Resources/WhisperModels/"
fi

echo "已生成：$APP"
echo "双击 $APP_NAME.app 即可在菜单栏启动 Whisper 服务"
