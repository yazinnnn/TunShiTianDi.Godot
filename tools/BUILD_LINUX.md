# Linux 桌面与掌机版

Linux 版和 Windows 版共用一套 2D 画布，主场景、存档和设置完全一致。导出分 `x86_64` 和 `arm64` 两个包，都不带 32 位版本：`arm64` 要求 glibc 2.28 以上，`x86_64` 基线模板在 Ubuntu 20.04 容器里编译，要求 glibc 2.31 以上。

## 目标平台

| 包 | CPU 基线 | 编译标志 | 目标设备 | 纹理格式 | 最低 glibc |
| --- | --- | --- | --- | --- | --- |
| `linux-x86_64` | x86-64（SSE2），不含 v2/v3/v4 指令 | `-march=x86-64 -mtune=generic` | 普通 PC、老笔记本、二合一平板 | S3TC/BPTC | 2.31 |
| `linux-arm64` | ARMv8.0-A（Cortex-A53 同代） | 官方模板，无 ARMv8.1+ 指令 | H700 掌机（RG35XX-H/SP、RG40XX、RG28XX 等） | ETC2/ASTC | 2.28 |

`x86_64` 包不依赖 AVX、FMA、BMI、POPCNT、AES-NI，Sandy/Ivy Bridge、Core 2 这一代机器可以正常启动。`arm64` 包不使用 SVE、点积、FP16、I8MM 等 ARMv8.1 以上的扩展，H700 的 Cortex-A53 不会碰到非法指令。

## 为什么 x86_64 要自己编模板

Godot 4.7.2 官方 `linux_release.x86_64` 模板里混进了 BMI2（`shlx`/`shrx`）、`popcnt`、`tzcnt`、`aesenc`/`aesdec` 指令，普通运算路径上就有，没有运行时的 CPU 特性派发。这些指令在 Haswell 之前的 CPU 上会直接 `SIGILL`。项目要求“普通 x86 CPU 能跑”，所以 `x86_64` 用 `-march=x86-64` 重新编一份模板替换掉官方的。`arm64` 官方模板本身是 ARMv8.0-A，只有 glibc/libgcc outline-atomics 的 LSE 分支，那些分支前面有 `__aarch64_have_lse_atomics` 标志位检查，A53 上不会执行，可以直接用。

上游 `SConstruct` 里还有一行无条件给 x86_64 加 `-msse4.2 -mpopcnt`，那是按“2009 年以后的 CPU”做的折衷。`build_linux_template.sh` 会在编译前把它改成 `-msse2`，同时用 `-mno-sse3/-mno-ssse3/-mno-sse4.1/-mno-sse4.2/-mno-popcnt/-mno-bmi2/...` 显式关掉基线以上的扩展。脚本可重复执行，已经改过就跳过。

## 导出步骤

1. 安装 Godot 4.7.2 标准版，并在「管理导出模板」中安装同版本模板，或者把 `Godot_v4.7.2-stable_export_templates.tpz` 解到 `~/.local/share/godot/export_templates/4.7.2.stable/`。
2. 重建基线 x86_64 模板（只需要做一次，换引擎版本或换机器时重做）。

```bash
./tools/build_linux_template.sh --install --container
```

加 `--container` 会在 `ubuntu:20.04` 容器里编译，产物 glibc 下限为 2.31，兼容 Ubuntu 20.04 这类老系统；需要本机有 docker 或 podman。不加 `--container` 则直接在本机编译，glibc 下限会跟随宿主（例如 Ubuntu 22.04 是 2.35）。

脚本会克隆 `4.7.2-stable` 源码、用基线标志编译 `template_release`、校验指令集，然后把结果装进模板目录，官方原文件备份为 `linux_release.x86_64.official`。编译依赖见脚本头部注释，2 核机器上大约 40 分钟。加 `--install` 是必须的，否则导出仍会用官方模板。

3. 导出两个包。

```bash
export GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64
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

`.github/workflows/linux.yml` 在推送 `v*` tag 或手动 `workflow_dispatch` 时自动构建，不用本机装 Godot/编译模板：

- 在 `ubuntu-22.04` 上安装 Godot 4.7.2 与导出模板
- 首次运行用 `tools/build_linux_template.sh --install --container` 在 Ubuntu 20.04 容器里重建 x86_64 基线模板并缓存（缓存键包含脚本和校验脚本的哈希；Godot 版本变化会自动失效）
- 导入资源，导出并校验 `linux-x86_64` / `linux-arm64`
- 用 `tools/linux/ports/build_muos_package.sh` 额外打一个 muOS / PortMaster arm64 包
- 产物上传到 Actions artifact；tag 触发时附加到对应 GitHub Release（没有 Release 时自动建 draft）

第一次没有模板缓存时编译 Godot 约 20～40 分钟，之后命中缓存主要只剩导出和打包。手动运行可以在 Actions 页面填可选 `version` 覆盖压缩包版本号。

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

另外还会检查动态符号里的 `GLIBC_x.y` 下限。这个下限由编译模板时用的 glibc 决定：自建的 x86_64 模板在 Ubuntu 20.04 容器（glibc 2.31）里编译，包要求 glibc 2.31；arm64 用官方模板，只要 2.28。想兼容更老的发行版，就换更老的容器重编 x86_64 模板，再用 `MAX_GLIBC_X86_64=2.28` 之类的数值覆盖校验上限。

基线校验目标：`glibc 2.28`（arm64）、`glibc 2.31`（x86_64，Ubuntu 20.04 容器构建）；x86_64 二进制不允许任何 VEX 指令或 v2 以上指令，arm64 二进制只允许大纲原子操作派发分支里的 LSE。实际符号版本和指令集以每次导出时 `check_linux_abi.py` 的输出与 CI 结果为准。用 `qemu-aarch64` 或真机验证时，`--headless --quit-after 90` 能正常加载 ROM 数据即说明资源包和引擎动态库都没问题。

## 掌机部署

Batocera/Knulli 这类的固件可以当作端口程序塞进去：把 `tools/linux/ports/` 里的入口脚本和配置放好，再把 `linux-arm64` 目录放到端口目录的 `TunShiTianDi/` 子目录，在「端口」分类里就能启动。muOS 用 `tools/linux/ports/build_muos_package.sh` 生成它专用的 `ROMS/Ports` + `ports/tunshitiandi/game.squashfs` 布局，详见下面的「muOS + PortMaster」。

- 画面：工程默认 `gl_compatibility`，`window/size/mode=3` 直接全屏。256×240 的画布在 640×480 上按整数倍放大，`stretch/aspect=expand`。H700 的 Mali-G31 走 GLES 3.x，云影和 CRT 滤镜是可选项，帧率不够时先在「设置 → 画面设置」里关掉。
- 手柄：走 evdev，A/B、Start、十字键和左摇杆已按标准 Linux 手柄映射，接上就能用，也可以在「设置 → 按键映射」里改。
- 存档：和桌面版同一套 `user://Records`，换机器前把整个目录拷走。

## 无 X 启动（DRM/KMS）

Godot 4.7.2 的 Linux 平台只有三个显示驱动：`x11`、`wayland`、`headless`，没有 DRM/KMS 后端。`platform/linuxbsd/` 下只有 `x11/` 和 `wayland/` 两个实现，官方提案 godot-proposals#6364（Add display driver to support Linux DRM/KMS environment）至今没有合并。降版本也解决不了：Godot 3.x 官方同样只有 X11。

所以无 X 固件走的是“用合成器接 DRM”这条路，和 PortMaster 一致：他们的 Godot 3.x 用 Cebion/frt 的 `platform=frt`（KMSDRM + SDL2），Godot 4 直接发 WestonPack，用 Weston 包一层。

`tools/linux/ports/drm-kiosk.sh` 就是这套配置，按顺序尝试：

1. 已经有 `WAYLAND_DISPLAY` 或 `DISPLAY` → 直接跑游戏。
2. `cage` 存在 → `cage -s --` 单应用 kiosk，wlroots 的 DRM 后端，常驻内存最小，没有面板和装饰。
3. `weston` 存在（含 WestonPack 的路径）→ 后台起 `--backend=drm --idle-time=0`，有 `kiosk-shell.so` 就用它，等 socket 出现再启动游戏，退出时一起收掉。
4. 都没有 → 打印一段能直接照做的提示，不静默黑屏。

配套 `weston-kiosk.ini` 关掉屏保和面板，`Godot` 侧设 `GODOT_WAYLAND_DISABLE_LIBDECOR=1` 省掉窗口装饰依赖，`XDG_RUNTIME_DIR` 固件没有就建一个。

先决条件是 Mesa 有 GBM 平台（panfrost 有）。没有 GBM 的固件（H700 这类闭源 Mali 方案）见下一节，WestonPack 会自动伪造 DRM 设备绕过这个限制。

### muOS + PortMaster

muOS 上不需要 `cage`，也不该自己写 DRM 后端：**PortMaster 的 WestonPack 就是为这件事准备的**，官方 Godot 4 端口全部走这条路。

H700 在 muOS 上没有 `/dev/dri`，`modetest -c` 会返回 `drmGetDevices2() failed ... -2`，`eglinfo` 也没预装。WestonPack 的 `westonwrap.sh` 对这种环境有专门处理，运行日志里会出现

```
System does not have GBM/DRM support, setting up fake DRM device
```

它自己 `mknod` 一个 `/dev/dri/card0`，用 headless weston 加 crusty 提供 X11（`crusty_x11egl`），Godot 就是以 X11 客户端身份跑起来的，不需要真的 DRM。调用形式固定为

```sh
WESTON_HEADLESS_WIDTH=640 WESTON_HEADLESS_HEIGHT=480 \
  /tmp/weston/westonwrap.sh headless noop kiosk crusty_x11egl \
    ./TunShiTianDi.arm64 --rendering-driver opengl3_es --audio-driver ALSA --resolution 640x480 -f
```

**目录结构（muOS 实测，SD1 与 SD2 都适用，两个都在时优先 SD2）：**

| 内容 | 路径 |
| --- | --- |
| 入口脚本 | `<SD卡根>/ROMS/Ports/TunShiTianDi.sh` |
| 游戏文件 | `<SD卡根>/ports/tunshitiandi/`（`ports` 是小写） |
| PortMaster 本体 | `<SD卡根>/MUOS/PortMaster/`，运行时在 `MUOS/PortMaster/libs/` |
| 运行时实际文件名 | `weston_pkg_0.2.squashfs`（没有 `.aarch64` 中缀） |

**只读部分打成 squashfs。** `tools/linux/ports/build_muos_package.sh` 把 arm64 引擎和 pck 合成一个 `game.squashfs`（gzip、128K 块；muOS 内核的 squashfs 不支持 zstd），启动脚本挂到 `/tmp/tsdt` 后直接跑，存档写到 `ports/tunshitiandi/conf/`。引擎 67 MB + pck 84 MB → 91 MB，比散文件省 40%。入口脚本还带 `run_game.sh`（覆盖 SDL3 手柄映射，避开 westonwrap/source control.txt 重置）和 `exit_hotkey.py`（SELECT+START / MENU+START / R2+SELECT+B 发 SIGTERM 退出）。目录树（`ROMS/`、`ports/`）与 README 一并生成，解压到 SD 根即可。

> 注意：导出模板用 `disable_path_overrides=yes` 编译，`--main-pack` 会被引擎直接拒绝（`compiled without support for path overrides`）。引擎按「可执行文件同目录、同 basename 的 `.pck`」自动找包，所以 squashfs 里必须保留 `TunShiTianDi.arm64` + `TunShiTianDi.pck` 这个配对，不能改名。

**两种发货形态，按需选：**

| 形态 | 体积 | 优点 | 代价 |
| --- | --- | --- | --- |
| 自带 4.7.2 引擎（当前） | 91 MB（squashfs） | 引擎版本和 `project.godot` 严格对齐，PortMaster 升级运行时也不影响 | 略大 |
| 只发 `.pck`，用 PortMaster 的 `godot_4.7.1` 运行时 | 约 84 MB 散包 | 和生态一致 | 4.7.1 跑 4.7.2 导出的包要实测；需要把 pck 改成运行时 basename 才认；运行时版本由 PortMaster 决定 |

其余两条路在 muOS 上不合适：自写 KMSDRM DisplayServer 得自己发引擎，PortMaster 生态里没有对应运行时，等于放弃它的分发；降到 3.x 用 FRT 要整项目回迁。

### 三种做法的工作量

| 做法 | 改引擎 | 改动量 | 后续成本 |
| --- | --- | --- | --- |
| 合成器 kiosk（本仓库采用） | 否 | 启动脚本 ~70 行 + ini，零引擎改动 | 固件升级后重测一次；多一个进程，常驻约 10～25 MB |
| 给 Godot 4 写 KMSDRM DisplayServer | 是，fork 引擎 | 参照 `display_server_x11.cpp`（7604 行）、`display_server_wayland.cpp`（2620 行）+ `wayland_thread.cpp`（6333 行），最小可用实现约 1500～2500 行 C++：DisplayServer 子类 + EGL/GBM surfaceless 上下文 + page flip + libinput 输入 + scons 平台段 | 每次大版本跟 DisplayServer 虚函数表，一个版本约 2～5 天 |
| 降到 Godot 3.x 用 FRT | 是，换引擎 | 整个工程从 4.x 回迁：`gl_compatibility` 不存在、typed GDScript 语法、`FastNoiseLite`、4.x 的资源和场景格式都要改，几十个文件 | 永久双轨维护 |

第三条是唯一“几乎不用自己写引擎代码”的现成 KMSDRM 方案，代价是把整个项目降回 3.x，不划算。第二条能一劳永逸拿到干净的单进程输出，但等于长期维护一个引擎分支。按目前需求，第一条最合适。

## 已知限制

- 只有 64 位包。H700 是 aarch64，32 位 ARM 固件（老 RG35XX 的 armhf 系统）装不上。
- 需要 OpenGL 3.3 / GLES 3.0 以上的驱动。纯软件渲染（llvmpipe）能启动但帧率不够。
- 老内核（4.9）上 `.note.ABI-tag` 会提示 5.15，这只是 glibc 的建议标记，实际能跑；真正卡住的是 glibc 版本，低于各自下限（arm64 2.28 / x86_64 2.31）的固件需要升级系统。
- 手柄热插拔依赖 udev，容器或极简固件里没有 udev 时手柄不会自动识别。