#!/usr/bin/env bash
# 把 build/linux-x86_64/ 打包成单文件 AppImage。
#
#   ./tools/export_linux.sh x86_64 --versioned   # 先生成 x86_64 包
#   ./tools/build_appimage.sh                    # 再打 AppImage
#
# AppRun 默认沿用系统 XDG 目录（~/.local/share/godot/app_userdata/...）；
# 在 AppImage 同目录放一个 <文件名>.portable 空文件即可启用便携模式，
# 存档和配置改存到 AppImage 旁的 data/ 与 config/。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(sed -n 's/^config\/version="\([0-9.]*\)".*/\1/p' "$ROOT/project.godot" | head -1)"
SRC="$ROOT/build/linux-x86_64"
BIN="$SRC/TunShiTianDi.x86_64"
PCK="$SRC/TunShiTianDi.pck"
ICON="$ROOT/icon.png"
TOOL="${APPIMAGETOOL:-$ROOT/build/appimagetool-x86_64.AppImage}"
RUNTIME="${APPIMAGE_RUNTIME:-$ROOT/build/runtime-x86_64}"
STAGE="$ROOT/build/_appimage"
APPDIR="$STAGE/TunShiTianDi.AppDir"
OUT="$ROOT/build/TunShiTianDi-HD2D-v$VERSION-Linux-x86_64.AppImage"

[ -x "$BIN" ] || { echo "缺少 $BIN，先运行 tools/export_linux.sh x86_64" >&2; exit 1; }
[ -f "$PCK" ] || { echo "缺少 $PCK，先运行 tools/export_linux.sh x86_64" >&2; exit 1; }
[ -f "$ICON" ] || { echo "缺少图标 $ICON" >&2; exit 1; }

if [ ! -x "$TOOL" ]; then
    echo "==> 下载 appimagetool"
    mkdir -p "$(dirname "$TOOL")"
    curl -fsSL -o "$TOOL" \
        "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
    chmod 755 "$TOOL"
fi
if [ ! -f "$RUNTIME" ]; then
    echo "==> 下载 AppImage type2 runtime"
    mkdir -p "$(dirname "$RUNTIME")"
    curl -fsSL -o "$RUNTIME" \
        "https://github.com/AppImage/type2-runtime/releases/download/continuous/runtime-x86_64"
fi

rm -rf "$STAGE" "$OUT" "$OUT.sha256"
mkdir -p "$APPDIR/usr/bin" "$APPDIR/licenses"

cp "$BIN" "$APPDIR/usr/bin/TunShiTianDi.x86_64"
cp "$PCK" "$APPDIR/usr/bin/TunShiTianDi.pck"
chmod 755 "$APPDIR/usr/bin/TunShiTianDi.x86_64"
cp "$ICON" "$APPDIR/tunshitiandi.png"

cat > "$APPDIR/tunshitiandi.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=吞食天地 HD-2D
Name[en]=TunShiTianDi HD-2D
Comment=吞食天地 HD-2D 版
Exec=TunShiTianDi
Icon=tunshitiandi
Categories=Game;RolePlaying;
Terminal=false
EOF

cat > "$APPDIR/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
# 默认沿用系统的 XDG 数据目录；AppImage 旁存在 <文件名>.portable 时启用便携模式。
if [ -n "${APPIMAGE:-}" ] && [ -f "${APPIMAGE}.portable" ]; then
  base="$(dirname "$APPIMAGE")"
  export XDG_DATA_HOME="$base/data"
  export XDG_CONFIG_HOME="$base/config"
  mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME"
fi
exec "$HERE/usr/bin/TunShiTianDi.x86_64" "$@"
EOF
chmod 755 "$APPDIR/AppRun"

cp "$ROOT/LICENSE" "$APPDIR/licenses/LICENSE.txt"
cp "$ROOT/THIRD_PARTY.md" "$APPDIR/licenses/THIRD_PARTY.md"
if [ -d "$ROOT/licenses" ]; then
    for f in "$ROOT"/licenses/*; do
        [ -f "$f" ] && cp "$f" "$APPDIR/licenses/"
    done
fi

echo "==> 生成 $OUT"
ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 "$TOOL" --no-appstream --runtime-file "$RUNTIME" "$APPDIR" "$OUT"
( cd "$ROOT/build" && sha256sum "$(basename "$OUT")" > "$(basename "$OUT").sha256" )
rm -rf "$STAGE"
ls -lh "$OUT" "$OUT.sha256"
