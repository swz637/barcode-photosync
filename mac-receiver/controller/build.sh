#!/bin/bash
# 构建「条码照片同步.app」菜单栏控制器。
#
# 完整发布包（供他人下载即用）：
#   1. 先用 PyInstaller 把 ../mac_receiver.py 打成独立可执行（onedir）：
#        cd mac-receiver && pyinstaller --noconfirm --clean --onedir \
#          --name mac_receiver mac_receiver.py
#   2. 再运行本脚本（默认读取 ../dist/mac_receiver，也可用环境变量覆盖）：
#        RECEIVER_DIST=/path/to/mac_receiver ./build.sh
#
# 若未提供接收器产物，则仅构建控制器（开发模式，沿用本机已有 launchd 配置）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/barcode-photosync-control.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/条码照片同步.app"
CONTENTS="$APP/Contents"

RECEIVER_DIST="${RECEIVER_DIST:-$ROOT/../dist/mac_receiver}"

mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
mkdir -p "$ROOT/.build-cache/swift" "$ROOT/.build-cache/clang"

CLANG_MODULE_CACHE_PATH="$ROOT/.build-cache/clang" xcrun swiftc \
  -O \
  -swift-version 5 \
  -module-cache-path "$ROOT/.build-cache/swift" \
  -framework AppKit \
  "$ROOT/main.swift" \
  -o "$CONTENTS/MacOS/BarcodePhotoSyncControl"

cp "$ROOT/Info.plist" "$CONTENTS/Info.plist"
chmod 755 "$CONTENTS/MacOS/BarcodePhotoSyncControl"
plutil -lint "$CONTENTS/Info.plist"

if [ -f "$ROOT/AppIcon.icns" ]; then
  cp "$ROOT/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
fi

# 嵌入独立接收器：安装后无需 Python 环境，首次启动自动注册 launchd 服务。
if [ -x "$RECEIVER_DIST/mac_receiver" ]; then
  ditto "$RECEIVER_DIST" "$CONTENTS/Resources/mac-receiver"
  echo "Embedded receiver: $RECEIVER_DIST"
else
  echo "Warning: 未找到接收器产物（$RECEIVER_DIST），本次仅构建控制器。" >&2
  echo "Warning: 发布前请先用 PyInstaller 打包 mac_receiver.py，见脚本头部说明。" >&2
fi

xattr -cr "$APP"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

rm -rf "$ROOT/build"
mkdir -p "$ROOT/build"
ditto "$APP" "$ROOT/build/条码照片同步.app"
printf 'Built: %s\n' "$ROOT/build/条码照片同步.app"