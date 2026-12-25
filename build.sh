#!/bin/bash
# 编译并打包「桌面吧台」.app —— 通用二进制（Apple Silicon + Intel）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/桌面吧台.app"
OUT="$ROOT/.build/DeskBarArcade"

mkdir -p "$ROOT/.build"

# 某些沙箱/终端会注入 DYLD_LIBRARY_PATH，会让 swiftc 找不到自带 dylib
run_swiftc() { env -u DYLD_LIBRARY_PATH swiftc "$@"; }

SRCS=$(find "$ROOT/src" -name '*.swift' | sort)

echo "▶ 编译 arm64 …"
run_swiftc -O -target arm64-apple-macos14.0 \
  -framework AppKit -framework SwiftUI -o "$ROOT/.build/DeskBarArcade_arm" $SRCS

echo "▶ 编译 x86_64 …"
run_swiftc -O -target x86_64-apple-macos14.0 \
  -framework AppKit -framework SwiftUI -o "$ROOT/.build/DeskBarArcade_x86" $SRCS

echo "▶ 合成通用二进制 …"
lipo -create -output "$OUT" "$ROOT/.build/DeskBarArcade_arm" "$ROOT/.build/DeskBarArcade_x86"

echo "▶ 打包 …"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$OUT" "$APP/Contents/MacOS/DeskBarArcade"
cp "$ROOT/resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/resources/AppIcon.icns" ]; then
  cp "$ROOT/resources/AppIcon.icns" "$APP/Contents/AppIcon.icns"
  cp "$ROOT/resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

echo "▶ 签名 …"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "✔ 完成: $APP ($(lipo -archs "$APP/Contents/MacOS/DeskBarArcade"))"
