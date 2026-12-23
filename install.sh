#!/bin/bash
# 安装 EyeBar 到 /Applications 并启动
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

TARGET="/Applications/EyeBar.app"

# 如果目标已存在：仅当确认它是 EyeBar 时才替换，避免误删其它应用
if [ -e "$TARGET" ]; then
    EXISTING_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$TARGET/Contents/Info.plist" 2>/dev/null || true)"
    if [ "$EXISTING_ID" != "com.eyebar.EyeBar" ]; then
        echo "错误：$TARGET 已存在且不是 EyeBar，已中止安装以免覆盖。"
        exit 1
    fi
    echo "==> 检测到已安装的 EyeBar，正在替换..."
    rm -rf "$TARGET"
fi

pkill -x EyeBar 2>/dev/null || true
sleep 0.3

cp -R "build/EyeBar.app" "$TARGET"
open "$TARGET"

echo "==> 已安装到 $TARGET 并启动"
echo "    提示：可在“系统设置 > 通用 > 登录项与扩展”中把 EyeBar 设为登录时自动打开。"
