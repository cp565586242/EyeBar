#!/bin/bash
# 构建 EyeBar.app（无需 Xcode，仅需命令行工具链）
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="EyeBar"
BUILD_DIR="build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
MIN_MACOS="13.0"
ARCH="$(uname -m)"

echo "==> 编译 Swift 源码 ($ARCH)..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

swiftc -O \
    -swift-version 5 \
    -target "${ARCH}-apple-macos${MIN_MACOS}" \
    -framework AppKit \
    -framework CoreGraphics \
    -framework QuartzCore \
    -framework ScreenCaptureKit \
    -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME" \
    Sources/*.swift

cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

# 本地 ad-hoc 签名，保证 Bundle ID / 权限稳定
codesign --force --sign - --timestamp=none "$APP_BUNDLE" >/dev/null 2>&1

echo "==> 构建完成: $APP_BUNDLE"
