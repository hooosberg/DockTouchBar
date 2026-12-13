#!/bin/bash
# 验证 1.33 模块化功能：默认设置、像素图标、PixelButton 压暗/长按、KeepAwakeManager、BadgeView 与 DockBarController 状态联动。
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/tools
SOURCES=()
for file in Sources/DockTouchBar/*.swift; do
    [ "$(basename "$file")" = "main.swift" ] || SOURCES+=("$file")
done
swiftc "${SOURCES[@]}" tools/verify-modular-features/main.swift -o build/tools/verify-modular-features
build/tools/verify-modular-features "$@"
