# Linux 桌面与掌机版

Linux 版和 Windows 版共用一套 2D 画布，主场景、存档和设置完全一致。导出分 `x86_64` 和 `arm64` 两个包，都不带 32 位版本：`arm64` 要求 glibc 2.34 以上，`x86_64` 基线模板在 Ubuntu 22.04 容器里编译，要求 glibc 2.35 以上。

## 目标平台

| 包 | CPU 基线 | 编译标志 | 目标设备 | 纹理格式 | 最低 glibc |
| --- | --- | --- | --- | --- | --- |
| `linux-x86_64` | x86-64（SSE2），不含 v2/v3/v4 指令 | `-march=x86-64 -mtune=generic` | 普通 PC、老笔记本、二合一平板 | S3TC/BPTC | 2.35 |
| `linux-arm64` | ARMv8.0-A（Cortex-A53 同代） | 官方模板，无 ARMv8.1+ 指令 | H700 掌机（RG35XX-H/SP、RG40XX、RG28XX 等） | ETC2/ASTC | 2.34 |

`x86_64` 包不依赖 AVX、FMA、BMI、POPCNT、AES-NI，Sandy/Ivy Bridge、Core 2 这一代机器可以正常启动。`arm64` 包不使用 SVE、点积、FP16、I8MM 等 ARMv8.1 以上的扩展，H700 的 Cortex-A53 不会碰到非法指令。

## 为什么 x86_64 要自己编模板

Godot 4.8 官方 `linux_release.x86_64` 模板里混进了 BMI2（`shlx`/`shrx`）、`popcnt`、`tzcnt`、`aesenc`/`aesdec` 指令，普通运算路径上就有，没有运行时的 CPU 特性派发。这些指令在 Haswell 之前的 CPU 上会直接 `SIGILL`。项目要求“普通 x86 CPU 能跑”，所以 `x86_64` 用 `-march=x86-64` 重新编一份模板替换掉官方的。`arm64` 官方模板本身是 ARMv8.0-A，只有 glibc/libgcc outline-atomics 的 LSE 分支，那些分支前面有 `__aarch64_have_lse_atomics` 标志位检查，A53 上不会执行，可以直接用。

上游 `SConstruct` 里还有一行无条件给 x86_64 加 `-msse4.2 -mpopcnt`，那是按“2009 年以后的 CPU”做的折衷。`build_linux_template.sh` 会在编译前把它改成 `-msse2`，并通过 SCons 的自定义选项 `ccflags`（小写；Godot 4.8 不认命令行大写 `CCFLAGS=`）传入 `-march=x86-64 -mtune=generic` 和 `-mno-sse3/-mno-ssse3/-mno-sse4.1/-mno-sse4.2/-mno-popcnt/-mno-bmi2/...`。脚本可重复执行，已经改过就跳过。

另外两条运行时分派的优化路径也会被显式关闭：编译 mbedTLS 前关掉 `MBEDTLS_AESNI_C`（不生成 `aesenc/aesdec`），给 zstd 传 `-DDYNAMIC_BMI2=0`（不生成 `shlx/shrx/sarx/bzhi`）。它们本来有 CPUID 保护，但直接关掉后 x86_64 模板里完全没有任何 v2 指令，ABI 闸门可以保持最严格的全量禁止。

## 导出步骤

1. 安装 Godot 4.8 标准版，并在「管理导出模板」中安装同版本模板，或者把 `Godot_v4.8-stable_export_templates.tpz` 解到 `~/.local/share/godot/export_templates/4.8.stable/`。
2. 重建基线 x86_64 模板（只需要做一次，换引擎版本或换机器时重做）。

```bash
./tools/build_linux_template.sh --install --container
```

加 `--container` 会在 `ubuntu:22.04`（Ubuntu 22.04）容器里编译，glibc 下限为 2.35（兼容 Ubuntu 22.04 及更新系统）。Godot 4.8 要求 GCC 11 以上和 Python 3.10 以上，Ubuntu 22.04 自带 GCC 11 与 Python 3.10，无需额外安装工具链。需要本机有 docker 或 podman。不加 `--container` 则直接在本机编译，glibc 下限会跟随宿主（例如 Ubuntu 22.04 是 2.35）。

脚本会克隆 `4.8-stable` 源码、用基线标志编译 `template_release`、校验指令集，然后把结果装进模板目录，官方原文件备份为 `linux_release.x86_64.official`。编译依赖见脚本头部注释，2 核机器上大约 40 分钟。加 `--install` 是必须的，否则导出仍会用官方模板。

3. 导出两个包。

```bash
export GODOT=/path/to/Godot_v4.8-stable_linux.x86_64
./tools/export_linux.sh --versioned            # 两个架构
./tools/export_linux.sh arm64 --versioned      # 只导出一个
```

导出前需要先导入资源（新克隆的工程第一次必须做）：

```bash
"$GODOT" --headless --path . --import
```

产物：

- `build/linux-x86_64/`：`TunShiTianDi.x86_64`、`TunShiTianDi.pck`、`play-tunshitiandi.sh`
- `build/linux-arm64/`：`TunShiTianDi.arm64`、`TunShiTianDi.pck`、`play-tunshitiandi.sh`
- `build/TunShiTianDi-HD2D-v1.0.0-Linux-x86_64.zip` 和 `...-Linux-arm64.zip`，附 `.sha256`

压缩包里带 README、CHANGELOG、许可、三张截图和构建说明，和 Windows 包一致。存档不进包，路径是 `~/.local/share/godot/app_userdata/吞食天地 Godot/Records`。

## GitHub Actions 自动构建

GitHub Actions 拆成两个工作流，都在推送 `v*` tag 或手动 `workflow_dispatch` 时自动构建，不用本机装 Godot/编译模板：

- `.github/workflows/linux-arm64.yml`：安装 Godot 4.8 与导出模板，导入资源，导出并校验 `linux-arm64`，用 `tools/linux/ports/build_portmaster.sh` 打通用 PortMaster 移植包
- `.github/workflows/linux-x86_64.yml`：缓存或重建 x86_64 基线模板（`tools/build_linux_template.sh --install --container`，缓存键包含脚本和校验脚本的哈希；Godot 版本变化会自动失效），导出并校验 `linux-x86_64`，再用 `tools/build_appimage.sh` 打单文件 AppImage

产物上传到 Actions artifact；tag 触发时附加到对应 GitHub Release（没有 Release 时自动建 draft）。第一次没有模板缓存时编译 Godot 约 20～40 分钟，之后命中缓存主要只剩导出和打包。

### x86_64 AppImage

```bash
./tools/export_linux.sh x86_64 --versioned
./tools/build_appimage.sh        # 产出 build/TunShiTianDi-HD2D-v1.0.7-Linux-x86_64.AppImage + .sha256
```

AppRun 默认沿用系统 XDG 数据目录，存档位置和普通 Linux 包一致；在 AppImage 同目录放一个同名 `.portable` 空文件即可启用便携模式，把 `XDG_DATA_HOME` / `XDG_CONFIG_HOME` 指向 AppImage 旁的 `data/` 与 `config/`。打包工具 appimagetool 会在首次运行时自动下载到 `build/`。

## 基线校验

`export_linux.sh` 每次导出后都会跑 `tools/check_linux_abi.py`，不通过就中断，坏包不会流出去。也可以单独跑：

```bash
python3 tools/check_linux_abi.py build/linux-x86_64/TunShiTianDi.x86_64 --arch x86_64
python3 tools/check_linux_abi.py build/linux-arm64/TunShiTianDi.arm64 --arch arm64
```

判定规则：

| 架构 | 直接判失败 |
| --- | --- |
| x86_64 | 以 `v` 开头的 VEX/EVEX 指令（AVX/AVX2/AVX-512）、`fma*`、`andn`/`bextr`/`blsi`/`bzhi`/`mulx`/`pdep`/`pext`/`rorx`/`sarx`/`shlx`/`shrx`、`popcnt`、`adcx`/`adox`、`aes*`/`pclmulqdq`/`sha*`；`tzcnt`/`lzcnt` 在老 CPU 上会退化成 `rep bsf/bsr`，不判失败（模板编译时仍用 `-mno-bmi` 关掉） |
| arm64 | SVE（`z`/`p` 寄存器）、`sdot`/`udot`/`usdot`/`mmla` 系、FP16（`fmlal*`/`fmlsl*`）、SM3/SM4/SHA512 扩展；LSE 原子指令（`ldadd`/`ldclr`/`ldset`/`ldeor`/`swp`/`cas`）必须在运行时标志位派发分支内，否则判失败 |

另外还会检查动态符号里的 `GLIBC_x.y` 下限。这个下限由编译模板时用的 glibc 决定：自建的 x86_64 模板在 Ubuntu 22.04 容器（glibc 2.35）里编译，包要求 glibc 2.35；arm64 用官方模板，只要 2.34。想兼容更老的发行版，就换更老的容器重编 x86_64 模板，再用 `MAX_GLIBC_X86_64=2.34` 之类的数值覆盖校验上限。

基线校验目标：`glibc 2.34`（arm64）、`glibc 2.35`（x86_64，Ubuntu 22.04 容器构建）；x86_64 二进制不允许任何 VEX 指令或 v2 以上指令，arm64 二进制只允许大纲原子操作派发分支里的 LSE。实际符号版本和指令集以每次导出时 `check_linux_abi.py` 的输出与 CI 结果为准。用 `qemu-aarch64` 或真机验证时，`--headless --quit-after 90` 能正常加载 ROM 数据即说明资源包和引擎动态库都没问题。

## 掌机部署：通用 PortMaster 移植包

掌机只保留一套通用 PortMaster profile，不再维护 muOS 专用包。`tools/linux/ports/` 的 `port.json` 直接声明必须的运行时，由 PortMaster / Harbourmaster 检查、下载和安装：

```json
"rtr": true,
"runtime": ["weston_pkg_0.2.squashfs"],
"arch": ["aarch64"],
"min_glibc": "2.34"
```

打包命令：

```bash
./tools/export_linux.sh arm64 --versioned
./tools/linux/ports/build_portmaster.sh        # 产出 build/TunShiTianDi.zip + .sha256
```

zip 约 94 MB，根目录按 Harbourmaster 约定放 `TunShiTianDi.sh`、`port.json`、`gameinfo.xml`、`README.md`，游戏数据放 `tunshitiandi/` 目录（`tunshitiandi.aarch64`、`tunshitiandi.pck`、`run_game.sh`、`screenshot.jpg`、`licenses/`）。

**各系统的目录由 PortMaster 框架处理，不需要逐系统适配。** 安装时 Harbourmaster 按当前固件的平台定义把顶层入口脚本放进脚本目录、其余内容放进移植包数据目录：

| 固件 | 入口脚本 | 数据目录 |
| --- | --- | --- |
| muOS | `<SD卡根>/ROMS/Ports/TunShiTianDi.sh` | `<SD卡根>/ports/tunshitiandi/`（`ports` 小写） |
| Batocera / Knulli / ROCKNIX | `/userdata/roms/ports/TunShiTianDi.sh` | `/userdata/roms/ports/tunshitiandi/` |

`TunShiTianDi.sh` 使用 PortMaster 标准前导（`control.txt`、`get_controls`、`$directory`、`$controlfolder`、`$ESUDO`、`$DEVICE_ARCH`、`$DISPLAY_WIDTH/$DISPLAY_HEIGHT`、`$GPTOKEYB2`、`pm_platform_helper`、`pm_finish`），没有写死任何 CFW 路径，也不需要按系统生成不同压缩包。

### 无 X 显示：WestonPack 0.2

Godot 4.8 的 Linux 平台只有 `x11`、`wayland`、`headless` 三个显示驱动，没有 DRM/KMS 后端（`platform/linuxbsd/` 下只有 `x11/` 和 `wayland/`，官方提案 godot-proposals#6364 未合并）。无 X 固件统一用 PortMaster 的 **WestonPack 0.2** 合成器层：

1. 入口脚本检查 `$controlfolder/libs/weston_pkg_0.2.squashfs`，缺失时调用 `harbourmaster --quiet --no-check runtime_check weston_pkg_0.2.squashfs`（port.json 的 `runtime` 已声明，PortMaster 安装时也会自动处理）。
2. 把运行库挂到 `/tmp/weston`，调用 `westonwrap.sh headless noop kiosk crusty_x11egl`。
3. H700 这类没有 `/dev/dri` 的设备由 westonwrap 自动 `mknod /dev/dri/card0` 伪造 DRM，weston 以 headless 后端 + crusty X11/EGL 提供显示，Godot 按默认 `x11` 驱动 + `--rendering-driver opengl3_es` 启动。

固定调用形式：

```sh
$ESUDO env "$weston_dir/westonwrap.sh" headless noop kiosk crusty_x11egl \
  XDG_DATA_HOME="$CONFDIR" "$GAMEDIR/run_game.sh" "$GAME_BIN" \
  --resolution "${DISPLAY_WIDTH}x${DISPLAY_HEIGHT}" -f \
  --rendering-driver opengl3_es --audio-driver ALSA
```

`run_game.sh` 是 westonwrap 的子命令包装：westonwrap 会先 source `control.txt` 并由 `get_controls` 重置 `SDL_GAMECONTROLLERCONFIG`。Godot 4.5+ 使用 SDL3，而 muOS 的 gamecontrollerdb 条目按 SDL2 按钮序号写（含音量键，整体差 2），所以只有检测到 `muOS-Input-Source` 设备时才按 SDL3 序号覆盖映射，其他固件保留 PortMaster 提供的映射。

**自带引擎，不用 `--main-pack`。** 导出模板用 `disable_path_overrides=yes` 编译，`--main-pack` 会被引擎拒绝（`compiled without support for path overrides`）；引擎按「可执行文件同目录、同 basename 的 `.pck`」自动找包。因此包里保留自带 Godot 4.8 引擎，并按要求改成 PortMaster 的 `tunshitiandi.aarch64` + `tunshitiandi.pck` 配对，不能只改名其中一个。

| 形态 | 体积 | 优点 | 代价 |
| --- | --- | --- | --- |
| 自带 4.8 引擎（当前） | 94 MB（zip） | 引擎版本和 `project.godot` 严格对齐，PortMaster 升级运行时也不影响 | 略大 |
| 只发 `.pck`，用 PortMaster 的 `godot_4.7.1` 运行时 | 约 84 MB 散包 | 和生态一致 | 4.7.1 跑 4.8 导出的包要实测；需要把 pck 改成运行时 basename 才认；运行时版本由 PortMaster 决定 |

存档通过 `XDG_DATA_HOME=$GAMEDIR/conf/` 放在 `ports/tunshitiandi/conf/`（实际路径 `conf/godot/app_userdata/吞食天地 Godot/Records`），和桌面版存档格式一致；手柄由游戏自己通过 evdev/SDL3 读取，`$GPTOKEYB2` 负责 SELECT+START 退出热键。muOS 上 `pm_platform_helper`（`mod_muOS.txt`）会把 `foreground_process` 写成游戏 basename，而 `proc_die.sh` 用 `pgrep -f <basename>` 会连带匹配 westonwrap/gptokeyb2；启动脚本等游戏进程出现后把 `foreground_process` 改为游戏 PID，退出时恢复 `muxfrontend`，并额外运行 `exit_hotkey.py` 监听 `/dev/muinput/*-source` 与 `muOS-Keys`（muOS 2606 的物理输入节点不是 `/dev/input/event1`）作为 SELECT+START / MENU+START / R2+SELECT+B 的兜底。

### 为什么不用自写 KMSDRM

| 做法 | 改引擎 | 改动量 | 后续成本 |
| --- | --- | --- | --- |
| 合成器 kiosk + WestonPack（本仓库采用） | 否 | 标准 PortMaster 启动脚本，零引擎改动 | 跟随 PortMaster 运行时升级重测；多一个进程，常驻约 10～25 MB |
| 给 Godot 4 写 KMSDRM DisplayServer | 是，fork 引擎 | 参照 `display_server_x11.cpp`（7604 行）、`display_server_wayland.cpp`（2620 行）+ `wayland_thread.cpp`（6333 行），最小可用实现约 1500～2500 行 C++：DisplayServer 子类 + EGL/GBM surfaceless 上下文 + page flip + libinput 输入 + scons 平台段 | 每次大版本跟 DisplayServer 虚函数表，一个版本约 2～5 天 |
| 降到 Godot 3.x 用 FRT | 是，换引擎 | 整个工程从 4.x 回迁：`gl_compatibility` 不存在、typed GDScript 语法、`FastNoiseLite`、4.x 的资源和场景格式都要改，几十个文件 | 永久双轨维护 |

第三条是唯一“几乎不用自己写引擎代码”的现成 KMSDRM 方案，代价是把整个项目降回 3.x，不划算。第二条能一劳永逸拿到干净的单进程输出，但等于长期维护一个引擎分支。按目前需求，第一条最合适。

## 已知限制

- 只有 64 位包。H700 是 aarch64，32 位 ARM 固件（老 RG35XX 的 armhf 系统）装不上。
- 需要 OpenGL 3.3 / GLES 3.0 以上的驱动。纯软件渲染（llvmpipe）能启动但帧率不够。
- 老内核（4.9）上 `.note.ABI-tag` 会提示 5.15，这只是 glibc 的建议标记，实际能跑；真正卡住的是 glibc 版本，低于各自下限（arm64 2.34 / x86_64 2.35）的固件需要升级系统。
- 手柄热插拔依赖 udev，容器或极简固件里没有 udev 时手柄不会自动识别。
