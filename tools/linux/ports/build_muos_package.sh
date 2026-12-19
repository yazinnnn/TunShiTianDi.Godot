#!/bin/sh
# 打 muOS / PortMaster 发行包：引擎+pck 合成只读 squashfs（gzip），带入口脚本。
# 用法：tools/linux/ports/build_muos_package.sh [版本号]
set -eu

VER="${1:-v1.0.0}"
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
SRC="$ROOT/build/linux-arm64"
OUT="$ROOT/build/TunShiTianDi-muos"
MKSQ="${MKSQUASHFS:-$(command -v mksquashfs || echo "$HOME/tools/squashfs-tools/squashfs-tools/mksquashfs")}"

[ -x "$SRC/TunShiTianDi.arm64" ] || { echo "缺少 $SRC/TunShiTianDi.arm64，先跑 tools/export_linux.sh arm64" >&2; exit 1; }
[ -f "$SRC/TunShiTianDi.pck" ] || { echo "缺少 pck" >&2; exit 1; }
[ -x "$MKSQ" ] || { echo "缺少 mksquashfs" >&2; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT/ROMS/Ports" "$OUT/ports/tunshitiandi"

echo "==> squashfs（gzip，128K 块；muOS 内核不支持 zstd squashfs）"
# 引擎和 pck 放 squashfs 根，挂载后路径即 /TunShiTianDi.arm64、/TunShiTianDi.pck
rm -rf "$ROOT/build/_sqstage"
mkdir -p "$ROOT/build/_sqstage"
cp "$SRC/TunShiTianDi.arm64" "$SRC/TunShiTianDi.pck" "$ROOT/build/_sqstage/"
"$MKSQ" "$ROOT/build/_sqstage" "$OUT/ports/tunshitiandi/game.squashfs" \
    -comp gzip -b 131072 -noappend -all-root -no-progress
rm -rf "$ROOT/build/_sqstage"

cp "$ROOT/tools/linux/ports/muos/TunShiTianDi.sh" "$OUT/ROMS/Ports/TunShiTianDi.sh"
cp "$ROOT/tools/linux/ports/muos/run_game.sh" "$OUT/ports/tunshitiandi/run_game.sh"
cp "$ROOT/tools/linux/ports/muos/exit_hotkey.py" "$OUT/ports/tunshitiandi/exit_hotkey.py"
chmod +x "$OUT/ROMS/Ports/TunShiTianDi.sh" "$OUT/ports/tunshitiandi/run_game.sh" "$OUT/ports/tunshitiandi/exit_hotkey.py"

cat > "$OUT/README.txt" <<'TXT'
吞食天地2 HD2D — muOS / PortMaster 版

安装
  1. 解压后把 ROMS/ 和 ports/ 两个目录合并进 SD 卡根目录（SD1 或 SD2 都行，两个都在就放 SD2）
       最终形态：
         <SD卡根>/ROMS/Ports/TunShiTianDi.sh
         <SD卡根>/ports/tunshitiandi/game.squashfs
  2. muOS：应用菜单 → 刷新列表，Ports 里会出现 TunShiTianDi
  3. 首次运行前确认 WestonPack 已装：
        ls /mnt/mmc/MUOS/PortMaster/libs | grep weston

结构说明
  game.squashfs  引擎 4.7.2(arm64) + TunShiTianDi.pck，只读，挂到 /tmp/tsdt
  存档位置      <SD卡根>/ports/tunshitiandi/conf/godot/app_userdata/吞食天地 Godot/Records
                跟着游戏目录走，删游戏前记得备份 conf/

运行参数
  渲染器 opengl3_es（Mali-G31 只有可靠的 GLES3），音频 ALSA，分辨率 640x480 全屏。
  显示走 WestonPack：H700 无 /dev/dri，westonwrap 会伪造 DRM 设备并起 crusty X11。
  手柄映射由 run_game.sh 覆盖 SDL_GAMECONTROLLERCONFIG 为 SDL3 序号
  （Godot 4.5+ 用 SDL3，westonwrap 会先 source control.txt 重置成 muOS 的 SDL2 映射）。

退出
  SELECT+START、MENU+START 或 R2+SELECT+B 都可以退出并回到 muOS 前端
  （exit_hotkey.py 监听物理手柄发 SIGTERM；muOS 对 external 内容的 Force Quit 本身匹配不到进程）。

排错
  黑屏/秒退，执行下面几条并把输出发出来：
    ls /dev/dri
    dmesg | grep -iE "mali|disp|drm" | tail -20
    ls /mnt/mmc/MUOS/PortMaster/libs
    cd <SD卡根>/ports/tunshitiandi && sh <SD卡根>/ROMS/Ports/TunShiTianDi.sh
TXT

cd "$ROOT/build"
ZIP="TunShiTianDi-HD2D-${VER}-muOS-arm64.zip"
rm -f "$ZIP" "$ZIP.sha256"
(cd "$OUT" && zip -qr "../$ZIP" .)
sha256sum "$ZIP" | tee "$ZIP.sha256"

echo "==> 完成"
ls -lh "$ZIP" "$OUT/ports/tunshitiandi/game.squashfs"
