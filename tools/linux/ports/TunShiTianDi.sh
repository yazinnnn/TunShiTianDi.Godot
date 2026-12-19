#!/bin/sh
# muOS / Batocera 端口入口。把解压后的 linux-arm64 目录放到 ports/TunShiTianDi/，
# 本脚本放 ports/ 下，在“端口”分类里启动。
# 没有 X 的固件会交给同目录的 drm-kiosk.sh 处理（cage → Weston → 已有显示服务）。
# 存档在 user://Records，实际路径是 ~/.local/share/godot/app_userdata/吞食天地 Godot/Records。

HERE="$(cd "$(dirname "$0")" && pwd)"
APPDIR="${APPDIR:-$HERE/TunShiTianDi}"

if [ -x "$HERE/drm-kiosk.sh" ]; then
    APPDIR="$APPDIR" exec "$HERE/drm-kiosk.sh" "$@"
fi

cd "$APPDIR" || exit 1
exec ./TunShiTianDi.arm64 --fullscreen "$@"
