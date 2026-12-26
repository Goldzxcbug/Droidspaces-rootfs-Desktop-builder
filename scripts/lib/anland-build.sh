#!/usr/bin/env bash

source "$(dirname -- "${BASH_SOURCE[0]}")/release-download.sh"

anland_package_family() {
    local desktop="${1:-}"
    local backend="${2:-}"

    [[ "$backend" == anland-wayland ]] || return 1
    case "$desktop" in
        kde|kde-mobile) printf '%s\n' kde ;;
        gnome) printf '%s\n' gnome ;;
        # Release 是 anland-session-packages / anland-session-manifest，
        # 正好是 anland-${family}-packages / anland-${family}-manifest 的形状。
        anland-next) printf '%s\n' session ;;
        niri|hyprland|mango|denial) printf '%s\n' "$desktop" ;;
        *) return 1 ;;
    esac
}

zygone_package_family() {
    local target="${1:-}"
    local desktop="${2:-}"
    local backend="${3:-}"

    [[ "$backend" == zygone-wayland ]] || return 1
    case "$desktop:$target" in
        niri:Debian-13|niri:Ubuntu-26) printf '%s\n' niri ;;
        hyprland:Fedora-43|hyprland:Fedora-44|hyprland:Fedora-45) printf '%s\n' hyprland ;;
        mango:Debian-13|mango:Ubuntu-26|mango:Fedora-43|mango:Fedora-44|mango:Fedora-45|mango:Arch)
            printf '%s\n' mango
            ;;
        denial:Debian-13|denial:Ubuntu-26|denial:Fedora-43|denial:Fedora-44|denial:Fedora-45|denial:Arch)
            printf '%s\n' denial
            ;;
        *) return 1 ;;
    esac
}

anland_prepare_release() {
    local family="${1:-}"
    local repository="${2:-}"
    local revision="${3:-}"
    local manifest_prefix="${4:-anland}"
    local manifest manifest_file label

    case "$manifest_prefix" in
        anland)
            case "$family" in kde|gnome|session|niri|hyprland|mango|denial) ;; *) return 1 ;; esac
            label="Anland"
            ;;
        zygone)
            case "$family" in niri|hyprland|mango|denial) ;; *) return 1 ;; esac
            label="Zygone"
            ;;
        *) return 1 ;;
    esac
    [[ "$repository" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || {
        echo "错误：Wayland 软件包仓库必须是 owner/repository 格式。" >&2
        return 1
    }

    ANLAND_RESOLVED_RELEASE_TAG="anland-${family}-packages"
    ANLAND_RESOLVED_REVISION="$revision"
    if [[ -n "$ANLAND_RESOLVED_REVISION" ]]; then
        [[ "$ANLAND_RESOLVED_REVISION" =~ ^[A-Za-z0-9._-]+$ ]] || {
            echo "错误：${label} 包 revision 格式无效。" >&2
            return 1
        }
        return
    fi

    command -v curl >/dev/null 2>&1 || {
        echo "错误：启用 ${label} 时需要 curl 读取软件包 Release 清单。" >&2
        return 1
    }
    manifest="${manifest_prefix}-${family}-manifest"
    manifest_file="$(mktemp)" || return 1
    if ! download_release_asset \
        "https://github.com/${repository}/releases/download/${ANLAND_RESOLVED_RELEASE_TAG}/${manifest}" \
        "$manifest_file" --retry 3 --connect-timeout 20; then
        rm -f -- "$manifest_file"
        echo "错误：无法下载 ${label} ${family^^} 包 Release 清单。" >&2
        return 1
    fi

    ANLAND_RESOLVED_REVISION="$(awk -F= '
        $1 == "format" { format = substr($0, index($0, "=") + 1) }
        $1 == "revision" { revision = substr($0, index($0, "=") + 1); revisions++ }
        END {
            if (format == "1" && revisions == 1 && revision ~ /^[A-Za-z0-9._-]+$/) {
                print revision
            }
        }
    ' "$manifest_file")"
    rm -f -- "$manifest_file"
    [[ -n "$ANLAND_RESOLVED_REVISION" ]] || {
        echo "错误：Release 清单缺少有效 revision。" >&2
        return 1
    }
}

zygone_prepare_release() {
    anland_prepare_release "${1:-}" "${2:-}" "${3:-}" zygone
}
