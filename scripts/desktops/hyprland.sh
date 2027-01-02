#!/usr/bin/env bash
set -euo pipefail

source "${ROOTFS_DIR:-}/etc/os-release"

desktop=hyprland
xdg_desktop=Hyprland

configure_environment() {
    local backend="${1:-}"
    local environment_file="${ROOTFS_DIR:-}/etc/environment"
    local assignment key
    local -a assignments=(
        XDG_SESSION_CLASS=user
        XDG_SESSION_TYPE=wayland
    )

    case "$backend" in
        anland-wayland)
            assignments+=(
                QT_QPA_PLATFORM=wayland
                ANLAND=1
                ANLAND_PRESENT_BACKEND=legacy
                ANLAND_SOCKET=/run/display.sock
            )
            if [[ "${DROIDSPACES_UNIVERSAL_GPU:-false}" != true && ! -f "${ROOTFS_DIR:-}/etc/droidspaces/gpu.conf" ]]; then
                assignments+=(
                    ANLAND_DRM_DEVICE=/dev/dri/renderD128
                    ANLAND_SKIP_IMPLICIT_SYNC_WAIT=1
                    XWAYLAND_GBM_DEVICE=/dev/dri/renderD128
                    MESA_LOADER_DRIVER_OVERRIDE=kgsl
                    GALLIUM_DRIVER=kgsl
                    FD_FORCE_KGSL=1
                    MESA_VK_DEVICE_SELECT_FORCE_DEFAULT_DEVICE=1
                )
            fi
            ;;
        zygone-wayland)
            assignments+=(
                'QT_QPA_PLATFORM="wayland;xcb"'
            )
            ;;
        *)
            echo "$desktop 显示后端无效：$backend" >&2
            return 1
            ;;
    esac
    assignments+=("XDG_CURRENT_DESKTOP=$xdg_desktop" "XDG_SESSION_DESKTOP=$xdg_desktop")
    touch "$environment_file"
    for assignment in "${assignments[@]}"; do
        key="${assignment%%=*}"
        grep -q "^${key}=" "$environment_file" || printf '%s\n' "$assignment" >> "$environment_file"
    done
}

install_minimal_deb() {
    local -a packages=(
        xdg-desktop-portal xdg-desktop-portal-gtk
        kitty dolphin brightnessctl playerctl
        alacritty fuzzel wl-clipboard pipewire pipewire-alsa pipewire-pulse wireplumber upower
        mesa-utils vulkan-tools wayland-utils xdg-user-dirs
        fonts-noto-core fonts-noto-cjk fonts-noto-color-emoji
    )
    if [[ "${DISPLAY_BACKEND:-}" == zygone-wayland ]]; then
        packages+=(xwayland qt6-wayland)
        if [[ "$ID" == debian ]]; then
            cat > "${ROOTFS_DIR:-}/etc/apt/sources.list.d/droidspaces-hyprland.sources" <<'EOF'
Types: deb
URIs: https://deb.debian.org/debian
Suites: trixie-backports
Components: main
Architectures: arm64
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
            apt-get update
            # Hyprland 需要新版 libxkbcommon，kitty 的 X11 库必须与其版本一致。
            packages+=(
                hyprland/trixie-backports xdg-desktop-portal-hyprland/trixie-backports
                hyprlauncher/trixie-backports
                libxkbcommon0/trixie-backports libxkbcommon-x11-0/trixie-backports
            )
        else
            packages+=(hyprland xdg-desktop-portal-hyprland)
        fi
    fi
    apt-get install -y --no-install-recommends "${packages[@]}"
}

install_minimal_fedora() {
    local -a packages=(
        xdg-desktop-portal xdg-desktop-portal-gtk
        kitty dolphin brightnessctl playerctl
        alacritty fuzzel wl-clipboard pipewire pipewire-alsa pipewire-pulseaudio wireplumber upower
        glx-utils vulkan-tools wayland-utils xdg-user-dirs
        google-noto-sans-fonts google-noto-sans-cjk-fonts google-noto-color-emoji-fonts
    )
    if [[ "${DISPLAY_BACKEND:-}" == zygone-wayland ]]; then
        packages+=(xorg-x11-server-Xwayland qt6-qtwayland)
    fi
    dnf install -y --setopt=install_weak_deps=False "${packages[@]}"
}

install_minimal_arch() {
    local -a packages=(
        xdg-desktop-portal xdg-desktop-portal-gtk
        kitty dolphin hyprlauncher brightnessctl playerctl
        alacritty fuzzel wl-clipboard pipewire pipewire-alsa pipewire-pulse wireplumber upower
        mesa-utils vulkan-tools wayland-utils xdg-user-dirs
        noto-fonts noto-fonts-cjk noto-fonts-emoji
    )
    if [[ "${DISPLAY_BACKEND:-}" == zygone-wayland ]]; then
        packages+=(hyprland xdg-desktop-portal-hyprland xorg-xwayland)
    fi
    pacman -S --noconfirm --needed "${packages[@]}"
}

install_profile() {
    case "$ID:${VERSION_ID:-}" in
        debian:13*|ubuntu:26.04*) install_minimal_deb ;;
        fedora:43*|fedora:44*|fedora:45*) install_minimal_fedora ;;
        arch:*|archarm:*|archlinux:*) install_minimal_arch ;;
        *) echo "$desktop 不支持当前发行版：$ID ${VERSION_ID:-}" >&2; return 1 ;;
    esac
}

case "${1:-install}" in
    install) install_profile ;;
    configure-environment) configure_environment "${2:-}" ;;
    *) echo "$desktop profile 操作无效：$1" >&2; exit 1 ;;
esac
