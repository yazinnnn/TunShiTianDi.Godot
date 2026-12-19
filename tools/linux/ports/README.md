# 吞食天地 HD-2D · PortMaster 包

面向 muOS / Knulli / Batocera 这类无 X 的固件。Godot 4 没有 DRM/KMS 后端，画面靠 PortMaster 的 WestonPack（Weston 合成器）送出去，这也是 PortMaster 官方 Godot 4 端口的做法。本目录同时包含通用 PortMaster 布局和 muOS 专用布局（`muos/` + `build_muos_package.sh`）。

## 目录

```
ports/
├── TunShiTianDi.sh        # 入口，转给 drm-kiosk.sh
├── drm-kiosk.sh           # 显示后端选择：WestonPack → cage → weston → 已有 X/Wayland
├── weston-kiosk.ini       # weston 兜底时用：关屏保、关面板
├── port.json
├── gameinfo.xml
├── README.md
└── TunShiTianDi/          # 游戏本体，从 Linux arm64 发行包解压
    ├── TunShiTianDi.arm64
    ├── TunShiTianDi.pck
    └── cover.png          # 可选，封面
```

## 安装

1. PortMaster → Options → Runtime Manager，装 **WestonPack**（运行时文件 `weston_pkg_0.2.squashfs`，落在 `/mnt/mmc/MUOS/PortMaster/libs/`）。H700 没有 `/dev/dri`，全靠它伪造 DRM 并起 crusty X11。注意实际文件名没有 `.aarch64` 中缀。
2. 通用 PortMaster 布局：把本目录放到 `ports/TunShiTianDi/`，游戏本体放同目录的 `TunShiTianDi/` 子目录，在端口分类里启动。本目录的 `drm-kiosk.sh` 只用于本地调试。
3. muOS 正式发行包不在这里手拼，跑 `tools/linux/ports/build_muos_package.sh v1.0.0`，产出 `<SD卡根>/ROMS/Ports/TunShiTianDi.sh` + `<SD卡根>/ports/tunshitiandi/game.squashfs` 的目录树（后者是引擎+pck 的 gzip squashfs，muOS 内核不支持 zstd），同时带上 `run_game.sh`（SDL3 手柄映射覆盖）和 `exit_hotkey.py`（退出热键）。`muos/TunShiTianDi.sh` 是 muOS 发行用入口。

存档：桌面版和通用 PortMaster 在 `~/.local/share/godot/app_userdata/吞食天地 Godot/Records`，和桌面版格式一致；muOS 打包版把 `XDG_DATA_HOME` 指到游戏目录的 `conf/`，实际在 `<SD卡根>/ports/tunshitiandi/conf/godot/app_userdata/吞食天地 Godot/Records`。

## 说明

- 自带 Godot 4.7.2 引擎，不依赖 PortMaster 的 `godot_4.x` 运行时，版本和 `project.godot` 严格对齐。
- 渲染器固定 `--rendering-driver opengl3_es`，搭配 WestonPack 的 `crusty_x11egl` 通道；Mali-G31 只有可靠的 GLES3 路径。
- 不要加 `--display-driver wayland`：WestonPack 在无 DRM 设备上提供的是 X11，Godot 默认的 x11 后端才是对的。
- 手柄走 Godot 自己的 evdev 输入，不需要 `gptokeyb`；按键可在游戏内「设置 → 按键映射」修改。
- `port.json` 里 `runtime` 留空，WestonPack 由玩家在 Runtime Manager 装，避免版本号写死后自动下载失败。
