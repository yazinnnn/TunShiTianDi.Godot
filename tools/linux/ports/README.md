# 吞食天地 HD-2D · 通用 PortMaster 移植包

面向 muOS / Knulli / Batocera / ROCKNIX 等无 X 的掌机固件。Godot 4 没有 DRM/KMS 后端，显示统一交给 PortMaster 的 **WestonPack 0.2** 运行库；`port.json` 已把 `weston_pkg_0.2.squashfs` 写进 `attr.runtime`，由 PortMaster / Harbourmaster 检查并安装。

## 包内布局

`tools/linux/ports/build_portmaster.sh` 生成 `build/TunShiTianDi.zip`，zip 根是 Harbourmaster 约定的布局：

```
TunShiTianDi.zip
├── TunShiTianDi.sh              # PortMaster 入口脚本（标准 control.txt 前导）
├── port.json                    # 元数据，声明 runtime 依赖
├── gameinfo.xml
├── README.md
└── tunshitiandi/                # 游戏数据目录（= port.json 的 items 目录）
    ├── tunshitiandi.aarch64     # Godot 4.8 arm64 引擎
    ├── tunshitiandi.pck
    ├── run_game.sh              # westonwrap 子命令包装（修正 muOS 与 ZyperOS 的手柄识别）
    ├── exit_hotkey.py           # muOS 物理手柄退出组合兜底（读 /dev/muinput/*-source）
    ├── screenshot.jpg
    └── licenses/
```

PortMaster / Harbourmaster 安装时会按当前固件决定落盘位置：入口脚本放到固件的 ports 脚本目录，其余文件放进 `<ports>/tunshitiandi/`。例如 muOS 是 `<SD卡根>/ROMS/Ports/TunShiTianDi.sh` + `<SD卡根>/ports/tunshitiandi/`；Batocera 两者都在 `/userdata/roms/ports/`。**不需要为每个系统单独打目录结构**。

## 构建

```bash
./tools/export_linux.sh arm64 --versioned       # 先产出 build/linux-arm64/
./tools/linux/ports/build_portmaster.sh         # 再打 build/TunShiTianDi.zip + .sha256
```

## 运行时行为

- 入口脚本用 PortMaster 标准前导读取 `control.txt`，使用 `$directory`、`$controlfolder`、`$ESUDO`、`$DEVICE_ARCH`、`$DISPLAY_WIDTH/HEIGHT`、`$GPTOKEYB2`、`pm_platform_helper`、`pm_finish` 这些框架变量/函数，不写死任何 CFW 的绝对路径。
- 启动前检查 `libs/weston_pkg_0.2.squashfs`，缺失时调用 `harbourmaster --quiet --no-check runtime_check`，再挂到 `/tmp/weston`，调用 `westonwrap.sh headless noop kiosk crusty_x11egl`。
- 存档通过 `XDG_DATA_HOME=$GAMEDIR/conf/` 放在 `ports/tunshitiandi/conf/`，Godot 实际路径是 `ports/tunshitiandi/conf/godot/app_userdata/吞食天地 Godot/Records`。
- 渲染固定 `--rendering-driver opengl3_es`、`--audio-driver ALSA`，窗口 `-f`，分辨率取 `$DISPLAY_WIDTH x $DISPLAY_HEIGHT`。
- 手柄由游戏自身通过 evdev/SDL3 读取；`$GPTOKEYB2` 负责 SELECT+START 退出热键。`run_game.sh` 在检测到 `muOS-Input-Source` 输入设备时才用 SDL3 排序的映射覆盖 `SDL_GAMECONTROLLERCONFIG`，其他固件沿用 `get_controls` 提供的映射。
- ZyperOS（Trim UI Brick）的机身手柄没有摇杆轴，SDL3 不把它识别为手柄。入口脚本让 `gptokeyb2 -x` 读机身按键并虚拟成 Xbox 360 手柄，`run_game.sh` 只放行这个虚拟手柄；同时用 `WESTON_CONFIG` 关掉 Weston 的 `require-input`，否则没有键鼠时 Weston 会退出。其他固件不走这条分支。
- muOS 的退出用 `exit_hotkey.py` 兜底：检测到 `/dev/muinput` 时监听物理手柄（`/dev/muinput/*-source`，同时打开 `muOS-Keys`），收到 SELECT+START / MENU+START / R2+SELECT+B 后只给游戏进程发 SIGTERM。muOS 2606 的物理输入节点不是 `/dev/input/event1`（该节点通常不存在），而是 `/dev/muinput/h700-source`；`foreground_process=external` 时系统 `proc_die.sh` 按名字 `pgrep -f` 也匹配不到游戏，且改 `foreground_process` 为进程名会把 westonwrap 一并杀死，所以不修改系统状态。其他固件不启动这个 watcher。
- 自带 Godot 4.8 引擎，不使用 PortMaster 的 `godot_4.x` 运行时；`disable_path_overrides=yes` 编译导致 `--main-pack` 不可用，所以二进制和 pck 必须保持 `tunshitiandi.aarch64` / `tunshitiandi.pck` 配对。
