#!/bin/bash
# 编译并打包「桌面吧台」.app
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/桌面吧台.app"
BIN="$ROOT/.build/DeskBarArcade"

mkdir -p "$ROOT/.build"

echo "▶ 编译 …"
swiftc -O \
  -target arm64-apple-macos14.0 \
  -framework AppKit -framework SwiftUI \
  -o "$BIN" \
  $(find "$ROOT/src" -name '*.swift' | sort)

echo "▶ 打包 …"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DeskBarArcade"
cp "$ROOT/resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/resources/AppIcon.icns" ]; then
  cp "$ROOT/resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

echo "▶ 签名 …"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "✔ 完成: $APP"
