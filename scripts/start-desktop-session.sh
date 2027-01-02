#!/usr/bin/env bash
set -euo pipefail

config="${DROIDSPACES_DESKTOP_CONFIG:-/etc/droidspaces-desktop.conf}"
[[ -r "$config" ]] || { echo "缺少桌面配置文件：$config" >&2; exit 1; }
source "$config"

zygone_prep='while [ ! -S /run/zygone/wayland-0 ]; do sleep 0.5; done; set -a; [ -r /run/droidspaces.env ] && . /run/droidspaces.env; [ -r /run/zygone/env ] && . /run/zygone/env; set +a; export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-/run/zygone/wayland-0}"; unset ANLAND ANLAND_SOCKET ANLAND_DRM_DEVICE ANLAND_SKIP_IMPLICIT_SYNC_WAIT ANLAND_NO_DRM_DEVICE XWAYLAND_FORCE_SURFACELESS XWAYLAND_SURFACELESS_DEVICE'

anland_gpu_wrap() {
    local supports_no_drm="$1"
    shift
    local cmd='' arg escaped
    for arg in "$@"; do
        printf -v escaped '%q' "$arg"
        cmd+="${cmd:+ }$escaped"
    done
    # Run these checks inside the login shell. Each compositor/runtime owns its
    # capability marker under ${ANLAND_CAPABILITY_ROOT:-/usr/lib/anland}/<dir>/no-drm.
    # KWin keeps ANLAND_KWIN_GPU_DIR and its packaged gpu-profile.sh helper.
    if [[ $supports_no_drm == kwin ]]; then
        cat <<'KWIN_SESSION'
export ANLAND_BACKEND_SUPPORTS_NO_DRM=0
unset ANLAND_NO_DRM_DEVICE XWAYLAND_FORCE_SURFACELESS XWAYLAND_SURFACELESS_DEVICE
ds_kwin_dir=${ANLAND_KWIN_GPU_DIR:-${ANLAND_CAPABILITY_ROOT:-/usr/lib/anland}/kwin}
if [[ -f $ds_kwin_dir/gpu-profile.sh && ! -L $ds_kwin_dir/gpu-profile.sh && -r $ds_kwin_dir/gpu-profile.sh ]]; then
    export ANLAND_GPU_PROFILE_SCRIPT="$ds_kwin_dir/gpu-profile.sh"
    if [[ -f $ds_kwin_dir/no-drm && ! -L $ds_kwin_dir/no-drm && -r $ds_kwin_dir/no-drm && $(<"$ds_kwin_dir/no-drm") == 1 ]]; then
        export ANLAND_BACKEND_SUPPORTS_NO_DRM=1
    fi
fi
KWIN_SESSION
    elif [[ $supports_no_drm == hyprland || $supports_no_drm == mango || $supports_no_drm == gnome || $supports_no_drm == denial || $supports_no_drm == anland-session ]]; then
        cat <<CAP_SESSION
export ANLAND_BACKEND_SUPPORTS_NO_DRM=0
unset ANLAND_NO_DRM_DEVICE XWAYLAND_FORCE_SURFACELESS XWAYLAND_SURFACELESS_DEVICE
ds_cap_root=\${ANLAND_CAPABILITY_ROOT:-/usr/lib/anland}
ds_cap_dir="\$ds_cap_root/${supports_no_drm}"
ds_cap_profile="\$ds_cap_dir/gpu-profile.sh"
if [[ ! -f \$ds_cap_profile || -L \$ds_cap_profile || ! -r \$ds_cap_profile ]]; then
    ds_cap_profile="\${ANLAND_GPU_PROFILE_SCRIPT:-\$ds_cap_root/gpu-profile.sh}"
fi
if [[ -f \$ds_cap_profile && ! -L \$ds_cap_profile && -r \$ds_cap_profile ]]; then
    export ANLAND_GPU_PROFILE_SCRIPT="\$ds_cap_profile"
    if [[ -f \$ds_cap_dir/no-drm && ! -L \$ds_cap_dir/no-drm && -r \$ds_cap_dir/no-drm && \$(<"\$ds_cap_dir/no-drm") == 1 ]]; then
        export ANLAND_BACKEND_SUPPORTS_NO_DRM=1
    fi
fi
CAP_SESSION
    else
        printf 'export ANLAND_BACKEND_SUPPORTS_NO_DRM=%s\n' "$supports_no_drm"
    fi
    cat <<'GPU_SESSION'
ds_gpu_exec=${DROIDSPACES_GPU_SESSION_EXEC:-/usr/local/libexec/droidspaces/gpu-session-exec}
ds_gpu_profile=${ANLAND_GPU_PROFILE_SCRIPT:-/usr/lib/anland/gpu-profile.sh}
GPU_SESSION
    printf 'if [[ -x $ds_gpu_exec ]]; then exec "$ds_gpu_exec" -- %s; elif [[ -r $ds_gpu_profile ]]; then source "$ds_gpu_profile" && anland_gpu_profile_apply || exit 1; fi\nexec %s' "$cmd" "$cmd"
}

universal_gpu_wrap() {
    local prefix="$1"
    shift
    local cmd='' arg escaped
    for arg in "$@"; do
        printf -v escaped '%q' "$arg"
        cmd+="${cmd:+ }$escaped"
    done
    cat <<EOF
${prefix}
export ANLAND_BACKEND_SUPPORTS_NO_DRM=0
export ANLAND_GPU_PROFILE_SCRIPT=/nonexistent/droidspaces-non-anland-profile
ds_gpu_exec=\${DROIDSPACES_GPU_SESSION_EXEC:-/usr/local/libexec/droidspaces/gpu-session-exec}
if [[ -x \$ds_gpu_exec ]]; then exec "\$ds_gpu_exec" -- ${cmd}; fi
exec ${cmd}
EOF
}

case "${DESKTOP:-}:${DISPLAY_BACKEND:-}" in
    none:x11) command_line='exit 0' ;;
    kde:x11) command_line="$(universal_gpu_wrap 'export DISPLAY="${DISPLAY:-:5}"' startplasma-x11)" ;;
    kde:anland-wayland) command_line="$(anland_gpu_wrap kwin startplasma-wayland)" ;;
    kde:zygone-wayland) command_line="$(universal_gpu_wrap "${zygone_prep}" startplasma-wayland)" ;;
    kde-mobile:anland-wayland) command_line="$(anland_gpu_wrap kwin startplasmamobile)" ;;
    kde-mobile:zygone-wayland) command_line="$(universal_gpu_wrap "${zygone_prep}" startplasmamobile)" ;;
    gnome:anland-wayland) command_line="$(anland_gpu_wrap gnome gnome-session --session=gnome)" ;;
    gnome:zygone-wayland) command_line="$(universal_gpu_wrap "${zygone_prep}" gnome-session --session=gnome)" ;;
    # Anland Next 的会话本体就是包内的 anland-session（会话 D-Bus + wayland
    # 链接 + rootless Xwayland + mini-wm），不经过任何桌面环境。用 /usr/bin 下
    # 的系统路径，不依赖用户家目录里的副本；XDG_RUNTIME_DIR 由脚本自己算，
    # systemd 用户管理器不可用时它只告警继续，所以不需要用户级单元先起来。
    anland-next:anland-wayland) command_line="$(anland_gpu_wrap anland-session /usr/bin/anland-session)" ;;
    niri:anland-wayland) command_line="$(anland_gpu_wrap 1 /usr/bin/niri-anland)" ;;
    niri:zygone-wayland) command_line="$(universal_gpu_wrap "${zygone_prep}" /usr/bin/niri)" ;;
    hyprland:anland-wayland) command_line="$(anland_gpu_wrap hyprland /usr/bin/hyprland-anland)" ;;
    hyprland:zygone-wayland) command_line="$(universal_gpu_wrap "${zygone_prep}" /usr/bin/Hyprland)" ;;
    mango:anland-wayland) command_line="$(anland_gpu_wrap mango /usr/bin/mango-anland)" ;;
    mango:zygone-wayland) command_line="$(universal_gpu_wrap "${zygone_prep}; export WLR_BACKENDS=wayland" /usr/bin/mango)" ;;
    denial:anland-wayland) command_line="$(anland_gpu_wrap denial /usr/bin/denial-anland)" ;;
    denial:zygone-wayland) command_line="$(universal_gpu_wrap "${zygone_prep}" /usr/bin/denial-zygone)" ;;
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
