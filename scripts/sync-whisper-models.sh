#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${1:-$HOME/Library/Application Support/autoCut/WhisperModels}"
DEST="$ROOT/Resources/WhisperModels"

if [[ ! -d "$SRC/models" ]]; then
  echo "源目录不存在或缺少 models/：$SRC" >&2
  exit 1
fi

mkdir -p "$DEST"
rsync -a --delete "$SRC/" "$DEST/"
du -sh "$DEST"
echo "已同步到 $DEST"
