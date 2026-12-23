#!/bin/bash
# 构建并重新启动 EyeBar（开发调试用，会先结束已在运行的 EyeBar 实例）
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

# 先退出旧的 EyeBar 实例，再启动新的
pkill -x EyeBar 2>/dev/null || true
sleep 0.3

open "build/EyeBar.app"
echo "==> EyeBar 已启动"
