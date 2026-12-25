#!/usr/bin/env bash

desktop_normalize() {
    case "${1:-}" in
        none) printf '%s\n' none ;;
        KDE|kde) printf '%s\n' kde ;;
        'KDE mobile'|kde-mobile) printf '%s\n' kde-mobile ;;
        GNOME|gnome) printf '%s\n' gnome ;;
        'Anland Next'|anland-next) printf '%s\n' anland-next ;;
        Niri|niri) printf '%s\n' niri ;;
        Hyprland|hyprland) printf '%s\n' hyprland ;;
        Mango|mango) printf '%s\n' mango ;;
        Denial|denial) printf '%s\n' denial ;;
        *) return 1 ;;
    esac
}

desktop_label() {
    case "${1:-}" in
        none) printf '%s\n' none ;;
        kde) printf '%s\n' KDE ;;
        kde-mobile) printf '%s\n' 'KDE mobile' ;;
        gnome) printf '%s\n' GNOME ;;
        anland-next) printf '%s\n' 'Anland Next' ;;
        niri) printf '%s\n' Niri ;;
        hyprland) printf '%s\n' Hyprland ;;
        mango) printf '%s\n' Mango ;;
        denial) printf '%s\n' Denial ;;
        *) return 1 ;;
    esac
}

display_backend_normalize() {
    case "${1:-}" in
        X11|x11|'') printf '%s\n' x11 ;;
        'Anland Wayland'|anland-wayland) printf '%s\n' anland-wayland ;;
        Zygone|zygone|'Zygone Wayland'|zygone-wayland) printf '%s\n' zygone-wayland ;;
        *) return 1 ;;
    esac
}

display_backend_label() {
    case "${1:-}" in
        x11) printf '%s\n' X11 ;;
        anland-wayland) printf '%s\n' Wayland ;;
        zygone-wayland) printf '%s\n' Zygone ;;
        *) return 1 ;;
    esac
}

known_targets() {
    printf '%s\n' Arch Debian-13 Fedora-43 Fedora-44 Fedora-45 Ubuntu-24 Ubuntu-25 Ubuntu-26
}

target_is_known() {
    case "${1:-}" in
        Debian-13|Ubuntu-24|Ubuntu-25|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;;
        *) return 1 ;;
    esac
}

resolve_target_dockerfile() {
    local input="${1:-}"
    local base_dir="${2:-.}"
    local stem dir candidate

    RESOLVED_TARGET=""
    RESOLVED_DOCKERFILE=""
    RESOLVED_FEDORA_VERSION=""

    [ -n "$input" ] || return 1

    dir="$(dirname -- "$input")"
    stem="$(basename -- "${input%.Dockerfile}")"

    case "$stem" in
        Fedora)
            RESOLVED_FEDORA_VERSION="${FEDORA_VERSION:-43}"
            RESOLVED_TARGET="Fedora-${RESOLVED_FEDORA_VERSION}"
            if [ -f "$input" ]; then
                RESOLVED_DOCKERFILE="$input"
            else
                RESOLVED_DOCKERFILE="$base_dir/Fedora.Dockerfile"
            fi
            ;;
        Fedora-*)
            RESOLVED_FEDORA_VERSION="${stem#Fedora-}"
            RESOLVED_TARGET="$stem"
            if [ "$dir" != "." ] && [ -f "$dir/Fedora.Dockerfile" ]; then
                RESOLVED_DOCKERFILE="$dir/Fedora.Dockerfile"
            elif [ -f "$base_dir/Fedora.Dockerfile" ]; then
                RESOLVED_DOCKERFILE="$base_dir/Fedora.Dockerfile"
            else
                RESOLVED_DOCKERFILE="Fedora.Dockerfile"
            fi
            ;;
        *)
            RESOLVED_TARGET="$stem"
            if [ -f "$input" ]; then
                RESOLVED_DOCKERFILE="$input"
            else
                candidate="${input%.Dockerfile}.Dockerfile"
                if [ -f "$candidate" ]; then
                    RESOLVED_DOCKERFILE="$candidate"
                elif [ -f "$base_dir/$stem.Dockerfile" ]; then
                    RESOLVED_DOCKERFILE="$base_dir/$stem.Dockerfile"
                else
                    RESOLVED_DOCKERFILE="$input"
                fi
            fi
            ;;
    esac
}

desktop_target_supported() {
    local target="${1:-}"
    local desktop="${2:-}"

    target_is_known "$target" || return 1
    case "$desktop" in
        none|kde) return 0 ;;
        kde-mobile)
            case "$target" in
                Debian-13|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;;
                *) return 1 ;;
            esac
            ;;
        gnome)
            case "$target" in Debian-13|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;; *) return 1 ;; esac
            ;;
        anland-next)
            case "$target" in
                Debian-13|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;;
                *) return 1 ;;
            esac
            ;;
        niri|hyprland|mango|denial)
            case "$target" in Debian-13|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;; *) return 1 ;; esac
            ;;
        *) return 1 ;;
    esac
}

desktop_backend_supported() {
    local target="${1:-}"
    local desktop="${2:-}"
    local backend="${3:-}"

    desktop_target_supported "$target" "$desktop" || return 1
    case "$desktop:$backend" in
        none:x11) return 0 ;;
        kde:x11)
            case "$target" in
                Debian-13|Ubuntu-24|Ubuntu-25|Ubuntu-26|Fedora-43|Fedora-44) return 0 ;;
                *) return 1 ;;
            esac
            ;;
        kde:anland-wayland|kde-mobile:anland-wayland)
            case "$target" in
                Debian-13|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;;
                *) return 1 ;;
            esac
            ;;
        gnome:anland-wayland)
            case "$target" in Debian-13|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;; *) return 1 ;; esac
            ;;
        kde:zygone-wayland|kde-mobile:zygone-wayland|gnome:zygone-wayland)
            case "$target" in
                Debian-13|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;;
                *) return 1 ;;
            esac
            ;;
        anland-next:anland-wayland)
            case "$target" in
                Debian-13|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;;
                *) return 1 ;;
            esac
            ;;
        niri:anland-wayland|hyprland:anland-wayland|mango:anland-wayland|denial:anland-wayland)
            case "$target" in Debian-13|Ubuntu-26|Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;; *) return 1 ;; esac
            ;;
        niri:zygone-wayland)
            case "$target" in Fedora-43|Fedora-44|Fedora-45|Arch) return 0 ;; *) return 1 ;; esac
            ;;
        hyprland:zygone-wayland)
            case "$target" in Debian-13|Ubuntu-26|Arch) return 0 ;; *) return 1 ;; esac
            ;;
        *) return 1 ;;
    esac
}

wayland_build_candidates() {
    case "${1:-}" in
        # Keep the Anland rolling release on its existing five distributions.
        anland-wayland) printf '%s\n' Debian-13 Ubuntu-26 Fedora-44 Fedora-45 Arch ;;
        zygone-wayland) known_targets ;;
        *) return 1 ;;
    esac
}

anland_archive_target() {
    case "${1:-}" in
        Debian-13) printf '%s\n' Debian13 ;;
        Ubuntu-26) printf '%s\n' ubuntu2604 ;;
        Fedora-43) printf '%s\n' Fedora43 ;;
        Fedora-44) printf '%s\n' Fedora44 ;;
        Fedora-45) printf '%s\n' Fedora45 ;;
        Arch) printf '%s\n' Arch ;;
        *) return 1 ;;
    esac
}
