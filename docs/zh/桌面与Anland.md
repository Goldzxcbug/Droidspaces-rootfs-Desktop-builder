[文档目录](README.md) · [项目主页](../../README.md)

# 桌面启动与 Wayland（Anland / Zygone）

## 桌面自动启动

启用 `desktop_autostart` 后，RootFS 会安装 `desktop-session.service`。它以 UID 1000 的普通用户运行，并读取 `/etc/droidspaces-desktop.conf` 选择会话。

| 桌面与后端 | 手动启动命令 |
| --- | --- |
| KDE + X11（Fedora 45 与 Arch 不支持） | `DISPLAY=:5 startplasma-x11` |
| KDE + Anland Wayland / Zygone | `startplasma-wayland` |
| KDE Mobile + Anland Wayland / Zygone | `startplasmamobile` |
| GNOME + Anland Wayland / Zygone | `gnome-session --session=gnome` |
| Anland Next | `/usr/bin/anland-session` |
| Niri + Anland Wayland | `/usr/bin/niri-anland` |
| Niri + Zygone | `start-desktop-session` |
| Hyprland + Anland Wayland | `/usr/bin/hyprland-anland` |
| Hyprland + Zygone | `start-desktop-session` |
| Mango + Anland Wayland | `/usr/bin/mango-anland` |
| Mango + Zygone | `start-desktop-session` |
| Denial + Anland Wayland | `/usr/bin/denial-anland` |
| Denial + Zygone | `start-desktop-session` |

服务在桌面异常退出后等待 2 秒重启；60 秒内连续失败超过 5 次会暂停重试。正常退出不会触发重启。

### X11

X11 桌面使用 `DISPLAY=:5`，需要在 Android 端安装并启动 Termux:X11。若关闭自动启动，可在容器内运行：

```bash
startplasma-x11
```

### Wayland 和 Anland 宿主端配置

Anland Wayland 支持 Debian 13、Ubuntu 26、Fedora 43/44/45 和 Arch。Fedora 45 与 Arch 的 KDE 仅支持 Wayland（Anland Wayland 或 Zygone Wayland）；在 Anland Wayland 下，KDE 使用 patched KWin/Xwayland，GNOME 使用 patched Mutter。GNOME 在这些发行版上安装完整桌面和基础应用。Niri、Hyprland、Mango、Denial 提供轻量会话、终端、XDG portal、音频和字体，用户可自行添加桌面应用。它们的 ARM64 包由 [`droidspaces-package`](https://github.com/Goldzxcbug/droidspaces-package) 发布，RootFS 构建时从对应 Release 安装。

在 Android 设备上完成以下准备：

1. 从 [Anland Releases](https://github.com/superturtlee/anland/releases) 下载并安装设备对应的 `virtual-drm-daemon.zip`，按该项目说明刷入并重启设备。
2. 从同一 Release 下载并安装 `app-debug.apk`。
3. 在 Droidspaces 容器设置中开启硬件访问。
4. 为容器启用特权模式，并开启 `nocaps`、`noseccomp`。
5. 按设备策略配置 SELinux；可启用宽容模式，或只允许 Anland 显示服务访问所需的 socket。
6. 在高级选项中添加绑定挂载：

   ```text
   /data/local/tmp/display_daemon.sock -> /run/display.sock
   ```

启动容器并以普通用户登录。KDE 可手动运行 `startplasma-wayland`；KDE Mobile 使用 `startplasmamobile`；GNOME 使用 `gnome-session --session=gnome`。

### Zygone 宿主端配置与使用

`zygone-wayland` 显示后端运行原版 Wayland 桌面与合成器（无需 Anland 补丁包；对发行版官方源未收录的合成器，由 [`droidspaces-package`](https://github.com/Goldzxcbug/droidspaces-package) 提供原版预编译包并通过 `install-zygone-compositor` 安装）：

- `KDE`、`KDE mobile`、`GNOME`：支持 Debian 13、Ubuntu 26、Fedora 43/44/45 和 Arch（使用发行版官方源）。
- `Niri`：支持 Debian 13、Ubuntu 26、Fedora 43/44/45 和 Arch。Fedora 43/44/45 与 Arch 使用官方源 `niri` + `xwayland-satellite`；Debian 13 与 Ubuntu 26 通过 `install-zygone-compositor niri` 从 `anland-niri-packages` Release 安装原版预编译包及 `xwayland-satellite`。
- `Hyprland`：支持 Debian 13、Ubuntu 26.04、Fedora 43/44/45 和 Arch。Debian 13 使用 [Debian Backports](https://packages.debian.org/trixie-backports/arm64/hyprland)，Ubuntu 26.04 使用 [Universe](https://packages.ubuntu.com/resolute/hyprland)（默认 `Super+R` 打开 Fuzzel），Arch 使用 `extra`；Fedora 43/44/45 通过 `install-zygone-compositor hyprland` 从 `anland-hyprland-packages` Release 安装原版预编译包。仅 Debian 13 的 Zygone Hyprland 镜像会启用 `trixie-backports`。
- `Mango`：支持 Debian 13、Ubuntu 26、Fedora 43/44/45 和 Arch。全部 6 个发行版均通过 `install-zygone-compositor mango` 从 `anland-mango-packages` Release 安装原版 `/usr/bin/mango` 与默认 `/etc/mango/config.conf`，并搭配系统原版 Xwayland。
- `Denial`：支持 Debian 13、Ubuntu 26、Fedora 43/44/45 和 Arch。全部 6 个发行版均通过 `install-zygone-compositor denial` 从 `anland-denial-packages` Release 安装预编译包与 `/usr/bin/denial-zygone` 启动入口（内部通过 `dbus-run-session deniald --backend winit --wayland` 嵌套运行并连接宿主 `/run/zygone/wayland-0`），并搭配系统原版 Xwayland 与 `dbus-run-session`（仅 `Anland Next` 为 Anland 专属）。

1. **宿主机准备**：在 Android 设备上安装 Zygone 的 KernelSU / Magisk 模块（`v1.3.0+`），确保宿主机常驻守护进程 `zygone daemon` 正在运行，并通过 `zygone check` 检查环境就绪。
2. **容器挂载与推荐配置**：Zygone RootFS 归档内置的 `container.config` 已自动配置 `enable_anland=0`、`enable_termux_x11=0`、`enable_pulseaudio=0` 以及绑定挂载：

   ```text
   /data/local/zygone/guest:/run/zygone
   ```

   如果手动配置容器，请确保添加该绑定挂载，并保持 Termux:X11 和 Anland 关闭。开机自启动时，`start-desktop-session` 会自动等待 `/run/zygone/wayland-0` 就绪并加载 `/run/zygone/env`。
3. **音频**：镜像自动安装 `/etc/pipewire/pipewire.conf.d/zygone.conf`，通过 PipeWire `pipe-tunnel` 将音频直接输出到 `/run/zygone/speaker`，无需启用 PulseAudio。
4. **返回 Android 与重新进入**：可通过 Zygone 菜单/手势随时返回 Android，桌面会话会在后台继续运行；需要切回桌面时，在宿主机执行 `zygone show`（或从 Zygone 入口重新打开）。
5. **缩放与屏幕方向**：请在 Zygone 菜单中调整显示缩放比例；**不要**在 KDE/GNOME 桌面内部旋转屏幕方向，以免与宿主机方向同步冲突。
6. **GNOME 运行模式**：GNOME 49/50（Ubuntu 26、Fedora 43/44/45、Arch）通过 systemd 用户级 drop-in 使用 `gnome-shell --devkit` 启动，并预加载 `mutter-devkit` 触控垫片（`/usr/local/lib/droidspaces/libmdk-touch-shim.so`）以同时保留触控、指针与键盘输入；Debian 13（GNOME 48）则通过 drop-in 使用 `gnome-shell --nested --wayland`。
7. **容器内 Zygone 实时控制与双模式切换**：在容器内运行 `droidspaces-tui`（主菜单 `[2]` 进入 Zygone 控制、`[B]` 切换显示模式）或直接运行 `droidspaces-zygone`：

   ```bash
   droidspaces-zygone                  # 打开交互式控制、体检与维护菜单
   droidspaces-zygone --status         # 查看 Zygone 挂载、音频、环境冲突与桌面体检
   droidspaces-zygone --set rotate 90  # 免 root 实时旋转屏幕（另支持 touchpad/mouse/scale/brightness/cutout）
   droidspaces-zygone --repair-config  # 一键修复容器侧 Zygone PipeWire/环境变量/GNOME 配置
   droidspaces-zygone --switch-backend anland-wayland  # 切换为 Anland Wayland
   droidspaces-zygone --switch-backend zygone-wayland  # 从 Anland 切换为 Zygone Wayland
   ```

   切换显示模式完成后，请按终端提示前往 Android 端 Droidspaces 应用同步启用/关闭 Anland、Termux:X11、PulseAudio 与对应绑定挂载，然后重启容器。

### Fcitx5 输入法

构建时开启 `enable_srf` 即可安装 Fcitx5。中文环境会预设拼音，进入桌面后在输入框按 `Ctrl+Space` 切换。Wayland 会话中的 GTK3/4 和较新的 Qt6 应用优先使用 Wayland 输入协议，XWayland 应用通过 XIM 或 GTK、Qt 输入法模块接入同一个 Fcitx5 实例。Anland Next 的原生 GTK、Qt 应用使用 Fcitx5 模块。

Wayland 镜像中的 Chrome 默认走 Wayland 输入法。要验证 XWayland 路径，退出已打开的 Chrome，再运行 `google-chrome --ozone-platform=x11`，在地址栏测试拼音。也可以使用 `GDK_BACKEND=x11` 或 `QT_QPA_PLATFORM=xcb` 分别启动 GTK 或 Qt 应用进行验证。

### 安装或更新 Anland 桌面组件

构建时会自动获取匹配包。若要在已运行的 ARM64 RootFS 中单独安装，可在容器内执行：

```bash
sudo install-anland-kde
```

GNOME 安装器可在 Debian 13、Ubuntu 26、Fedora 43/44/45 与 Arch Linux ARM 上使用：

```bash
sudo install-anland-gnome
```

安装器选项、下载源和校验方式见[脚本说明](../../scripts/README.md#anland-kde-安装器)。
