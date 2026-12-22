#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/barcode-photosync-control.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/条码照片同步.app"
CONTENTS="$APP/Contents"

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

xattr -cr "$APP"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

rm -rf "$ROOT/build"
mkdir -p "$ROOT/build"
ditto "$APP" "$ROOT/build/条码照片同步.app"
printf 'Built: %s\n' "$ROOT/build/条码照片同步.app"
