#!/bin/sh
# 无 X / 无 DRM 启动。H700 这类 Allwinner 方案在 muOS 上没有 /dev/dri，也没有 X，
# Godot 4 自己又只有 X11/Wayland 两个后端，所以靠 PortMaster 的 WestonPack：
# 它检测到没有 GBM/DRM 时会伪造一个 /dev/dri/card0，用 headless weston + crusty
# 提供 X11，Godot 以 X11 客户端身份跑。PortMaster 上的 Godot 4 / Java 端口都走这条路。
#
# 用法：直接执行，参数原样传给游戏。可用 APPDIR/PCK/BIN_NAME 覆盖默认值。
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
BIN_NAME="${BIN_NAME:-TunShiTianDi.arm64}"
PCK="${PCK:-TunShiTianDi.pck}"
APPDIR="${APPDIR:-$HERE/TunShiTianDi}"
[ -d "$APPDIR" ] || APPDIR="$HERE"

: "${XDG_RUNTIME_DIR:=/tmp/xdg-$(id -u)}"
export XDG_RUNTIME_DIR
[ -d "$XDG_RUNTIME_DIR" ] || { mkdir -p "$XDG_RUNTIME_DIR" 2>/dev/null && chmod 700 "$XDG_RUNTIME_DIR"; }

# Mali-G31 只有可靠的 GLES3 路径，渲染器显式指定；音频走 ALSA。
GODOT_ARGS="--rendering-driver opengl3_es --audio-driver ALSA"

cd "$APPDIR" || { echo "找不到游戏目录：$APPDIR" >&2; exit 1; }
[ -x "./$BIN_NAME" ] || { echo "找不到可执行文件：$APPDIR/$BIN_NAME" >&2; exit 1; }
[ -f "./$PCK" ] || { echo "找不到资源包：$APPDIR/$PCK" >&2; exit 1; }

RES="${DISPLAY_WIDTH:-640}x${DISPLAY_HEIGHT:-480}"

# 1. 已经有显示服务，直接用。
if [ -n "${WAYLAND_DISPLAY:-}" ] || [ -n "${DISPLAY:-}" ]; then
    exec "./$BIN_NAME" $GODOT_ARGS --fullscreen "$@"
fi

# muOS 的 PortMaster 实际在 /mnt/mmc/MUOS/PortMaster，其余 CFW 的路径一并列出。
find_controlfolder() {
    for d in /mnt/mmc/MUOS/PortMaster /mnt/sdcard/MUOS/PortMaster "$HOME/MUOS/PortMaster" \
        /opt/system/Tools/PortMaster /opt/tools/PortMaster \
        "${XDG_DATA_HOME:-$HOME/.local/share}/PortMaster" /MUOS/PortMaster /roms/ports/PortMaster; do
        [ -d "$d" ] && { echo "$d"; return; }
    done
}

CFDIR="$(find_controlfolder)"

# 2. PortMaster WestonPack：找 weston_pkg*.squashfs，挂到 /tmp/weston 后调 westonwrap.sh。
#    挂载点用 /tmp/weston 是为了和 PortMaster 自己的脚本一致，westonwrap 会按脚本位置找库。
WRAP=""
for base in /tmp/weston "$HOME/weston"; do
    [ -x "$base/westonwrap.sh" ] && { WRAP="$base/westonwrap.sh"; break; }
done

if [ -z "$WRAP" ] && [ -n "$CFDIR" ]; then
    SQ=$(ls "$CFDIR"/libs/weston_pkg*.squashfs 2>/dev/null | head -1)
    if [ -n "$SQ" ]; then
        mkdir -p /tmp/weston
        mount "$SQ" /tmp/weston 2>/dev/null ||
            sudo -n mount "$SQ" /tmp/weston 2>/dev/null ||
            echo "WestonPack 挂载失败：$SQ" >&2
        [ -x /tmp/weston/westonwrap.sh ] && WRAP=/tmp/weston/westonwrap.sh
    fi
fi

if [ -n "$WRAP" ]; then
    # 参数顺序照 PortMaster 官方 Godot 4 端口：backend/shell/渲染通道。
    # crusty_x11egl 表示 crusty 提供 X11 + EGL(OpenGLES)，与 Godot 的 opengl3_es 对应。
    WESTON_HEADLESS_WIDTH="${DISPLAY_WIDTH:-640}" \
    WESTON_HEADLESS_HEIGHT="${DISPLAY_HEIGHT:-480}" \
        exec "$WRAP" headless noop kiosk crusty_x11egl \
            "$APPDIR/$BIN_NAME" $GODOT_ARGS \
            --resolution "$RES" -f "$@"
fi

# 3. 有真 DRM 时可以用 cage 或 weston 直连。
if [ -d /dev/dri ] && command -v cage >/dev/null 2>&1; then
    exec cage -s -- "./$BIN_NAME" $GODOT_ARGS --fullscreen "$@"
fi

cat >&2 <<EOF
没有可用的显示服务。
  固件：$( [ -d /dev/dri ] && echo "有 /dev/dri" || echo "无 /dev/dri（H700 常见）" )
  PortMaster：${CFDIR:-未找到}
  westonwrap.sh：未找到
在 muOS 上这样做：
  1) PortMaster → Options → Runtime Manager → 安装 WestonPack
     文件会落在 $CFDIR/libs/weston_pkg_0.2.squashfs
     没有网络时手动把该文件拷进 libs/ 目录
  2) 重跑本脚本，它会自动挂载并调用 westonwrap.sh
EOF
exit 1