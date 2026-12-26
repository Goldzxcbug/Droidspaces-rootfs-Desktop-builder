#!/usr/bin/env bash
set -euo pipefail

config="${DROIDSPACES_DESKTOP_CONFIG:-/etc/droidspaces-desktop.conf}"
[[ -r "$config" ]] || { echo "缺少桌面配置文件：$config" >&2; exit 1; }
source "$config"

zygone_prep='while [ ! -S /run/zygone/wayland-0 ]; do sleep 0.5; done; set -a; [ -r /run/droidspaces.env ] && . /run/droidspaces.env; [ -r /run/zygone/env ] && . /run/zygone/env; set +a; export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-/run/zygone/wayland-0}"; unset ANLAND ANLAND_SOCKET ANLAND_DRM_DEVICE ANLAND_SKIP_IMPLICIT_SYNC_WAIT'

case "${DESKTOP:-}:${DISPLAY_BACKEND:-}" in
    none:x11) command_line='exit 0' ;;
    kde:x11) command_line='export DISPLAY="${DISPLAY:-:5}"; exec startplasma-x11' ;;
    kde:anland-wayland) command_line='exec startplasma-wayland' ;;
    kde:zygone-wayland) command_line="${zygone_prep}; exec startplasma-wayland" ;;
    kde-mobile:anland-wayland) command_line='exec startplasmamobile' ;;
    kde-mobile:zygone-wayland) command_line="${zygone_prep}; exec startplasmamobile" ;;
    gnome:anland-wayland) command_line='exec gnome-session --session=gnome' ;;
    gnome:zygone-wayland) command_line="${zygone_prep}; exec gnome-session --session=gnome" ;;
    # Anland Next 的会话本体就是包内的 anland-session（会话 D-Bus + wayland
    # 链接 + rootless Xwayland + mini-wm），不经过任何桌面环境。用 /usr/bin 下
    # 的系统路径，不依赖用户家目录里的副本；XDG_RUNTIME_DIR 由脚本自己算，
    # systemd 用户管理器不可用时它只告警继续，所以不需要用户级单元先起来。
    anland-next:anland-wayland) command_line='exec /usr/bin/anland-session' ;;
    niri:anland-wayland) command_line='exec /usr/bin/niri-anland' ;;
    niri:zygone-wayland) command_line="${zygone_prep}; exec /usr/bin/niri" ;;
    hyprland:anland-wayland) command_line='exec /usr/bin/hyprland-anland' ;;
    hyprland:zygone-wayland) command_line="${zygone_prep}; exec /usr/bin/Hyprland" ;;
    mango:anland-wayland) command_line='exec /usr/bin/mango-anland' ;;
    mango:zygone-wayland) command_line="${zygone_prep}; export WLR_BACKENDS=wayland; exec /usr/bin/mango" ;;
    denial:anland-wayland) command_line='exec /usr/bin/denial-anland' ;;
    denial:zygone-wayland) command_line="${zygone_prep}; exec /usr/bin/denial-zygone" ;;
    *)
        echo "不支持的桌面会话：${DESKTOP:-未设置}/${DISPLAY_BACKEND:-未设置}" >&2
        exit 1
        ;;
esac

if [[ "${DROIDSPACES_SESSION_DRY_RUN:-false}" == true ]]; then
    printf '%s\n' "$command_line"
    exit 0
fi

exec /bin/bash -lc "$command_line"
