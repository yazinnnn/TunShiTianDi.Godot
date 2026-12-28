#!/usr/bin/env bash
# 构建“基线 x86_64”导出模板并安装到 Godot 的模板目录。
#
# 为什么要自建：Godot 4.8 官方 linux_release.x86_64 里混入了 BMI2（shrx/shlx）、
# POPCNT、TZCNT、AES-NI 指令，在 Haswell 之前的 CPU（Sandy/Ivy Bridge、Core 2、
# 老赛扬和凌动）上会直接 SIGILL。本项目要求“普通 x86 CPU 能跑”，所以 x86_64
# 用 -march=x86-64 重新编译一份模板替换掉官方的。
#
# 为了兼容 Ubuntu 20.04/22.04 这类老系统，推荐用 --container 在 Debian 11 (bullseye)
# 容器里编：glibc 下限是 2.31。Godot 4.8 的 SConstruct 要求 Python >= 3.10，而
# Debian 11 自带的是 Python 3.9，所以容器里会额外下载一份独立的 Python 3.11。
# 不用容器直接在较新系统上编，glibc 下限会跟着宿主提高。
#
#   ./tools/build_linux_template.sh --container            # Debian 11 容器里编译并校验
#   ./tools/build_linux_template.sh --install --container  # 同时替换本机导出模板
#   ./tools/build_linux_template.sh                        # 直接在本机编译
#   ./tools/build_linux_template.sh --install              # 直接在本机编译并安装
#   GODOT_SRC=/path/to/godot ./tools/build_linux_template.sh
#
# 直接编译需要 gcc、scons>=4.5、pkg-config，以及 X11/Wayland/ALSA/PulseAudio/D-Bus/
# fontconfig/udev 的开发包。Ubuntu 22.04/24.04 上的完整依赖：
#   build-essential scons pkg-config libx11-dev libxcursor-dev libxrandr-dev
#   libxinerama-dev libxi-dev libgl1-mesa-dev libglu1-mesa-dev libasound2-dev
#   libpulse-dev libdbus-1-dev libudev-dev libfontconfig1-dev libfreetype6-dev
#   libwayland-dev libdecor-0-dev
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT_VERSION="${GODOT_VERSION:-4.8}"
GODOT_SRC="${GODOT_SRC:-$ROOT/build/godot-src}"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
INSTALL=0
CONTAINER=0

while [ $# -gt 0 ]; do
    case "$1" in
        --install) INSTALL=1; shift ;;
        --container) CONTAINER=1; shift ;;
        --src)
            [ $# -ge 2 ] || { echo "--src 需要一个目录参数" >&2; exit 2; }
            GODOT_SRC="$2"; shift 2 ;;
        *) echo "未知参数：$1" >&2; exit 2 ;;
    esac
done

# 在 Debian 11 容器里跑自己（glibc 2.31 + 独立 Python 3.11）；避免宿主系统的新 glibc 抬高发行包下限。
if [ "$CONTAINER" = 1 ] && [ "${TEMPLATE_IN_CONTAINER:-0}" != 1 ]; then
    if [ "$GODOT_SRC" != "$ROOT/build/godot-src" ]; then
        echo "容器模式下不要同时指定 --src（源码目录固定用 build/godot-src）" >&2
        exit 2
    fi
    RUNTIME="${CONTAINER_RUNTIME:-}"
    if [ -z "$RUNTIME" ]; then
        RUNTIME="$(command -v docker || command -v podman || true)"
    fi
    [ -n "$RUNTIME" ] || { echo "找不到 docker 或 podman，无法使用 --container" >&2; exit 1; }
    DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
    mkdir -p "$DATA_HOME"
    RUN_ARGS=()
    [ "$INSTALL" = 1 ] && RUN_ARGS+=(--install)
    exec "$RUNTIME" run --rm \
        -e TEMPLATE_IN_CONTAINER=1 \
        -e GODOT_VERSION="$GODOT_VERSION" \
        -e JOBS="$JOBS" \
        -e HOST_UID="$(id -u)" \
        -e HOST_GID="$(id -g)" \
        -v "$ROOT:$ROOT" \
        -v "$DATA_HOME:/root/.local/share" \
        -w "$ROOT" \
        debian:bullseye bash -lc '
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
# Debian 11 已进入归档：官方镜像的 bullseye-security pool 会陆续 404，
# 统一改用 archive.debian.org 的完整归档源（仍为 glibc 2.31）。
printf "%s\n" \
    "deb [check-valid-until=no] http://archive.debian.org/debian bullseye main" \
    "deb [check-valid-until=no] http://archive.debian.org/debian bullseye-updates main" \
    "deb [check-valid-until=no] http://archive.debian.org/debian-security bullseye-security main" \
    > /etc/apt/sources.list
apt-get -o Acquire::Check-Valid-Until=false update
apt-get install -y --no-install-recommends \
    build-essential pkg-config git ca-certificates curl xz-utils \
    libx11-dev libxcursor-dev libxrandr-dev libxinerama-dev libxi-dev \
    libgl1-mesa-dev libglu1-mesa-dev libasound2-dev libpulse-dev \
    libdbus-1-dev libudev-dev libfontconfig1-dev libfreetype6-dev \
    libwayland-dev
# Debian 11 自带的 Python 3.9 低于 Godot 4.8 SConstruct 要求的 3.10，
# 使用不依赖系统库的独立 Python 3.11 构建（仍需 glibc 2.31）。
curl -fsSL -o /tmp/python.tar.gz \
    "https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.11.18%2B20261215-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz"
mkdir -p /opt/python
tar -xzf /tmp/python.tar.gz -C /opt/python --strip-components=1
export PATH="/opt/python/bin:$HOME/.local/bin:$PATH"
python3 --version
python3 -m pip install --user "scons>=4.5,<5"
scons --version || true
./tools/build_linux_template.sh "$@"
chown -R "$HOST_UID:$HOST_GID" build /root/.local/share/godot/export_templates 2>/dev/null || true
' _ "${RUN_ARGS[@]}"
fi

# 基线 x86-64（SSE2）所允许的指令集，显式关掉比 -march 更高的全部扩展。
BASELINE_FLAGS="-O3 -march=x86-64 -mtune=generic
    -mno-sse3 -mno-ssse3 -mno-sse4 -mno-sse4.1 -mno-sse4.2
    -mno-popcnt -mno-abm -mno-bmi -mno-bmi2
    -mno-aes -mno-pclmul -mno-avx -mno-avx2 -mno-avx512f
    -mno-fma -mno-f16c -mno-xop
    -DDYNAMIC_BMI2=0"

if [ ! -d "$GODOT_SRC/.git" ]; then
    echo "==> 克隆 Godot $GODOT_VERSION 源码到 $GODOT_SRC"
    mkdir -p "$(dirname "$GODOT_SRC")"
    git clone --depth 1 --branch "${GODOT_VERSION}-stable" \
        https://github.com/godotengine/godot.git "$GODOT_SRC"
fi

echo "==> 关闭 Godot 默认给 x86_64 加的 -msse4.2 -mpopcnt"
python3 - "$GODOT_SRC/SConstruct" <<'PY'
import sys

path = sys.argv[1]
src = open(path, encoding="utf-8").read()
old = 'env.Append(CCFLAGS=["-msse4.2", "-mpopcnt"])'
new = 'env.Append(CCFLAGS=["-msse2"])  # 基线 x86-64，见 tools/BUILD_LINUX.md'
if old in src:
    open(path, "w", encoding="utf-8").write(src.replace(old, new))
    print("已改掉 SConstruct 里的 -msse4.2/-mpopcnt")
elif new in src:
    print("SConstruct 已是基线标志")
else:
    sys.exit("SConstruct 里找不到预期的 -msse4.2/-mpopcnt，请手动确认后重试")
PY

echo "==> 关闭 mbedTLS AES-NI 硬件路径（避免生成 aesenc/aesdec）"
python3 - "$GODOT_SRC" <<'PY'
import pathlib, sys

root = pathlib.Path(sys.argv[1])
# Godot 4.8 起 mbedTLS 使用 tf-psa-crypto，配置在 crypto_config.h；
# 更早的版本在 include/mbedtls/mbedtls_config.h。
candidates = [
    root / "thirdparty/mbedtls/tf-psa-crypto/include/psa/crypto_config.h",
    root / "thirdparty/mbedtls/include/mbedtls/mbedtls_config.h",
]
old = "#define MBEDTLS_AESNI_C\n"
new = "/* #define MBEDTLS_AESNI_C */  /* 基线 x86-64：关闭 AES-NI，见 tools/BUILD_LINUX.md */\n"
for path in candidates:
    if not path.is_file():
        continue
    src = path.read_text(encoding="utf-8")
    if old in src:
        path.write_text(src.replace(old, new, 1), encoding="utf-8")
        print(f"已关闭 {path.relative_to(root)} 的 MBEDTLS_AESNI_C")
        sys.exit(0)
    if new in src:
        print(f"{path.relative_to(root)} 的 MBEDTLS_AESNI_C 已是关闭状态")
        sys.exit(0)
sys.exit("找不到预期的 MBEDTLS_AESNI_C 定义，请手动确认后重试")
PY

echo "==> 关闭 zstd BMI2 动态派发（-DDYNAMIC_BMI2=0）"
echo "==> 编译 template_release（x86_64 基线，-j$JOBS）"
( cd "$GODOT_SRC" && scons -j"$JOBS" platform=linuxbsd target=template_release arch=x86_64 \
    production=yes lto=none debug_symbols=no ccflags="$BASELINE_FLAGS" )

TEMPLATE="$GODOT_SRC/bin/godot.linuxbsd.template_release.x86_64"
[ -f "$TEMPLATE" ] || { echo "模板未生成：$TEMPLATE" >&2; exit 1; }

echo "==> 校验模板指令集"
python3 "$ROOT/tools/check_linux_abi.py" "$TEMPLATE" --arch x86_64

if [ "$INSTALL" = 1 ]; then
    DEST="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/${GODOT_VERSION}.stable"
    mkdir -p "$DEST"
    if [ -f "$DEST/linux_release.x86_64" ] && [ ! -f "$DEST/linux_release.x86_64.official" ]; then
        cp -p "$DEST/linux_release.x86_64" "$DEST/linux_release.x86_64.official"
    fi
    install -m 755 "$TEMPLATE" "$DEST/linux_release.x86_64"
    install -m 755 "$TEMPLATE" "$DEST/linux_debug.x86_64"
    echo "==> 已替换 $DEST/linux_release.x86_64（官方原文件备份为 .official）"
else
    echo "模板位于 $TEMPLATE；加 --install 可直接替换本机导出模板。"
fi
