#!/usr/bin/env bash
#固化启动参数
set -euo pipefail

desktop="${1:-}"
backend="${2:-}"
autostart="${3:-}"
username="${4:-}"
rootfs="${ROOTFS_DIR:-}"
templates="${START_TEMPLATES_DIR:-/tmp/droidspaces-start}"
profile_dir="${DROIDSPACES_DESKTOP_PROFILE_DIR:-/usr/local/lib/droidspaces/desktops}"
config="$rootfs/etc/droidspaces-desktop.conf"

if [[ -r "$rootfs/etc/os-release" ]]; then
    source "$rootfs/etc/os-release"
fi

configure_anland_next_runtime() {
    local bashrc="$rootfs/home/$username/.bashrc"
    local kate_source="$rootfs/usr/share/applications/org.kde.kate.desktop"
    local kate_override="$rootfs/usr/local/share/applications/org.kde.kate.desktop"
    local kate_wrapper="$rootfs/usr/local/bin/kate"

    install -d -m 0755 "$(dirname "$bashrc")" "$(dirname "$kate_wrapper")"
    touch "$bashrc"

    sed -i '/^# BEGIN droidspaces-anland-next shell environment$/,/^# END droidspaces-anland-next shell environment$/d' "$bashrc"
    cat >> "$bashrc" <<'EOF'
# BEGIN droidspaces-anland-next shell environment
if [ -r "$HOME/.anlandx-env" ]; then
    while IFS= read -r droidspaces_anland_env; do
        case "$droidspaces_anland_env" in
            ''|'#'*) ;;
            *=*) export "$droidspaces_anland_env" ;;
        esac
    done < "$HOME/.anlandx-env"
fi
if [ -r "$HOME/.anlandx" ]; then
    droidspaces_anland_display=''
    IFS= read -r droidspaces_anland_display < "$HOME/.anlandx" || true
    case "$droidspaces_anland_display" in
        :[0-9]*) export DISPLAY="$droidspaces_anland_display" ;;
    esac
fi
unset droidspaces_anland_env droidspaces_anland_display
# END droidspaces-anland-next shell environment
EOF

    if [[ -f "$kate_source" ]]; then
        install -d -m 0755 "$(dirname "$kate_override")"
        if ! awk '
            /^\[Desktop Entry\]$/ { in_main_group = 1 }
            /^\[/ && $0 != "[Desktop Entry]" { in_main_group = 0 }
            in_main_group && /^Exec=/ && !replaced {
                print "Exec=kate -b %U"
                replaced = 1
                next
            }
            { print }
            END { exit replaced ? 0 : 1 }
        ' "$kate_source" > "$kate_override"; then
            cp "$kate_source" "$kate_override"
        fi
        chmod 0644 "$kate_override"
    fi

    cat > "$kate_wrapper" <<'EOF'
#!/bin/sh
for droidspaces_kate_arg in "$@"; do
    case "$droidspaces_kate_arg" in
        -b|--block) exec /usr/bin/kate "$@" ;;
    esac
done
exec /usr/bin/kate -b "$@"
EOF
    chmod 0755 "$kate_wrapper"
}

[[ "$desktop" =~ ^(none|[a-z][a-z0-9-]*)$ ]] || { echo "无效的桌面：$desktop" >&2; exit 1; }
case "$backend" in x11|anland-wayland|zygone-wayland) ;; *) echo "无效的显示后端：$backend" >&2; exit 1 ;; esac
case "$autostart" in true|false) ;; *) echo "无效的桌面自启动值：$autostart" >&2; exit 1 ;; esac
[[ -n "$username" ]] || { echo "必须指定桌面用户名" >&2; exit 1; }

if [[ "$desktop" == none && "$backend" != x11 ]]; then
    echo "不支持的桌面与显示后端组合：$desktop/$backend" >&2
    exit 1
fi
if [[ "$desktop" == kde && "$backend" == x11 && "$ID" =~ ^(arch|archarm|archlinux)$ ]]; then
    echo "Arch Linux 不支持 KDE X11；请使用 Anland Wayland 或 Zygone。" >&2
    exit 1
fi
if [[ "$desktop" =~ ^(kde-mobile|gnome|niri|hyprland|mango|denial)$ && "$backend" != anland-wayland && "$backend" != zygone-wayland ]]; then
    echo "不支持的桌面与显示后端组合：$desktop/$backend" >&2
    exit 1
fi
if [[ "$desktop" == anland-next && "$backend" != anland-wayland ]]; then
    echo "不支持的桌面与显示后端组合：$desktop/$backend" >&2
    exit 1
fi

cat > "$config" <<EOF
DESKTOP=$desktop
DISPLAY_BACKEND=$backend
EOF
chmod 0644 "$config"

resolve_start_template() {
    local name="$1"
    if [[ -f "$templates/$name" ]]; then
        printf '%s\n' "$templates/$name"
    elif [[ -f "$rootfs/usr/local/share/droidspaces/start/$name" ]]; then
        printf '%s\n' "$rootfs/usr/local/share/droidspaces/start/$name"
    else
        return 1
    fi
}

universal_gpu=false
if [[ ( "$backend" == anland-wayland || "$backend" == zygone-wayland || "$backend" == x11 ) && "$desktop" != none ]]; then
    if [[ "${ENABLE_UNIVERSAL_GPU:-false}" == true || -f "$rootfs/etc/droidspaces/gpu.conf" ]]; then
        universal_gpu=true
    fi
fi

# 桌面专属环境必须在 Dockerfile 完成 /etc/environment 后配置。
if [[ "$desktop" != none ]]; then
    profile="$profile_dir/$desktop.sh"
    [[ -x "$profile" ]] || { echo "桌面配置脚本不存在或不可执行：$profile" >&2; exit 1; }
    ROOTFS_DIR="$rootfs" DROIDSPACES_DESKTOP="$desktop" DROIDSPACES_UNIVERSAL_GPU="$universal_gpu" "$profile" configure-environment "$backend"
fi

if [[ "$desktop" == anland-next ]]; then
    configure_anland_next_runtime
fi

if [[ "$desktop" == kde && "$backend" == x11 && ! -e "$rootfs/home/$username/.config/kwinrc" ]]; then
    install -d -m 0755 "$rootfs/home/$username/.config"
    cat > "$rootfs/home/$username/.config/kwinrc" <<'EOF'
[Compositing]
Enabled=false
EOF
fi

if [[ "$desktop" == niri && "$backend" == zygone-wayland && ! -e "$rootfs/home/$username/.config/niri/config.kdl" ]]; then
    for niri_template in /etc/niri/config.kdl /usr/local/share/droidspaces/niri/default-config.kdl; do
        if [[ -s "$rootfs$niri_template" ]]; then
            install -Dm0644 "$rootfs$niri_template" "$rootfs/home/$username/.config/niri/config.kdl"
            break
        fi
    done
fi

# Ubuntu 26.04 的默认 Super+R 绑定使用了仓库中没有的 hyprlauncher。
if [[ "$desktop" == hyprland && "$backend" == zygone-wayland && "${ID:-}" == ubuntu ]]; then
    hypr_config="$rootfs/home/$username/.config/hypr/hyprland.conf"
    hypr_default="$rootfs/usr/share/hypr/hyprland.conf"
    if [[ ! -e "$hypr_config" && -s "$hypr_default" ]]; then
        install -Dm0644 "$hypr_default" "$hypr_config"
        sed -i 's/^\$menu = hyprlauncher$/$menu = fuzzel/' "$hypr_config"
    fi
fi

if [[ "$desktop" == mango && "$backend" == zygone-wayland && ! -e "$rootfs/home/$username/.config/mango/config.conf" && -s "$rootfs/etc/mango/config.conf" ]]; then
    install -Dm0644 "$rootfs/etc/mango/config.conf" "$rootfs/home/$username/.config/mango/config.conf"
fi

if [[ "${ENABLE_srf_ARG:-false}" == true ]]; then
    "$rootfs/usr/local/sbin/install-fcitx5" configure "$desktop" "$backend" "$username" "${ENABLE_zh_tz_ARG:-false}"
fi

if [[ -z "$rootfs" ]]; then
    chown -R "$username:$username" "/home/$username"
fi

if [[ "$desktop" == none ]]; then
    [[ "$autostart" == false ]] || { echo "桌面为 none 时不能启用自动启动" >&2; exit 1; }
    exit 0
fi

if [[ "$autostart" == true ]]; then
    install -Dm0644 "$templates/desktop-session.service" \
        "$rootfs/etc/systemd/system/desktop-session.service"
    install -d -m 0755 "$rootfs/etc/systemd/system/multi-user.target.wants"
    ln -sfn /etc/systemd/system/desktop-session.service \
        "$rootfs/etc/systemd/system/multi-user.target.wants/desktop-session.service"
fi

if [[ "$universal_gpu" == true ]]; then
    if [[ "$(id -u)" -eq 0 ]]; then
        install -d -m 0755 -o 1000 -g 1000 "$rootfs/var/lib/droidspaces-gpu"
    else
        install -d -m 0755 "$rootfs/var/lib/droidspaces-gpu"
    fi
    install -d -m 0755 "$rootfs/etc/tmpfiles.d"
    printf 'd /run/droidspaces-gpu 0755 1000 1000 -\n' > "$rootfs/etc/tmpfiles.d/droidspaces-gpu.conf"
    chmod 0644 "$rootfs/etc/tmpfiles.d/droidspaces-gpu.conf"

    if [[ -f "$rootfs/etc/systemd/system/desktop-session.service" ]]; then
        gpu_init_unit="$(resolve_start_template droidspaces-gpu-init.service)" || {
            echo "缺少 GPU 初始化单元模板：droidspaces-gpu-init.service" >&2
            exit 1
        }
        gpu_dropin="$(resolve_start_template desktop-session-gpu.conf)" || {
            echo "缺少桌面 GPU 依赖模板：desktop-session-gpu.conf" >&2
            exit 1
        }
        install -Dm0644 "$gpu_init_unit" \
            "$rootfs/etc/systemd/system/droidspaces-gpu-init.service"
        install -Dm0644 "$gpu_dropin" \
            "$rootfs/etc/systemd/system/desktop-session.service.d/20-gpu.conf"
    elif [[ "$autostart" == false ]]; then
        echo "提示：桌面自动启动已关闭（autostart=false），未安装 droidspaces-gpu-init.service。首次手动启动前请先执行 systemd-tmpfiles --create /etc/tmpfiles.d/droidspaces-gpu.conf（若 /run/droidspaces-gpu 尚未创建），再以 uid 1000 运行 /usr/local/libexec/droidspaces/gpu-init（或使用 droidspaces-gpu 配置）。" >&2
    fi
fi
