#!/usr/bin/env bash
# Shared build-time GPU driver installer/manager for Droidspaces rootfs images.
# Subcommands:
#   init-universal-state  Prepare universal /etc/droidspaces state before configure-desktop.
#   install               Install distro Mesa (universal) + isolated drivers, or legacy overlay.
#   finalize              Write post-extraction marker and clean build-only GPU artifacts.
set -euo pipefail

die() { printf 'install-rootfs-gpu-drivers: %s\n' "$*" >&2; exit 1; }
info() { printf -- '--> %s\n' "$*" >&2; }

is_universal_requested() {
    [ "${ENABLE_mesa_ARG:-}" = "true" ] &&
        [ "${DISPLAY_BACKEND:-}" = "anland-wayland" ] &&
        [ "${ENABLE_UNIVERSAL_GPU_ARG:-true}" = "true" ] &&
        [ -n "${DESKTOP:-}" ] &&
        [ "${DESKTOP:-}" != "none" ]
}

read_os_release_field() {
    local file="$1" key="$2" raw=''
    [ -r "$file" ] || return 1
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        case "$line" in
            "${key}="*)
                raw="${line#${key}=}"
                ;;
        esac
    done < "$file"
    case "$raw" in
        \"*\") raw="${raw#\"}"; raw="${raw%\"}" ;;
        \'*\') raw="${raw#\'}"; raw="${raw%\'}" ;;
    esac
    printf '%s\n' "$raw"
}

detect_distro_key() {
    local os_release="$1" id ver
    id="$(read_os_release_field "$os_release" ID)" || die "cannot read $os_release"
    ver="$(read_os_release_field "$os_release" VERSION_ID || true)"
    case "${id}:${ver}" in
        debian:13|debian:13.*) printf '%s\n' debian13 ;;
        ubuntu:26.04|ubuntu:26.04.*) printf '%s\n' ubuntu26 ;;
        arch:*|archarm:*|archlinux:*) printf '%s\n' arch ;;
        fedora:43|fedora:44|fedora:45|fedora:43.*|fedora:44.*|fedora:45.*) printf '%s\n' fedora ;;
        *) printf '%s\n' "unsupported:${id}:${ver}" ;;
    esac
}

find_missing_mali_abi_libs() {
    local official_root="$1"
    shift
    local -a search_dirs=("$@")
    if ((${#search_dirs[@]} == 0)); then
        search_dirs=(/usr/lib/aarch64-linux-gnu /usr/lib64 /usr/lib /lib/aarch64-linux-gnu /lib64 /lib)
    fi
    local lib dir found missing=""
    for lib in libLLVM.so.19.1 libdisplay-info.so.2; do
        found=false
        for dir in "${search_dirs[@]}"; do
            if [ -e "${official_root}${dir}/${lib}" ]; then
                found=true
                break
            fi
        done
        if [ "$found" = false ]; then
            missing="${missing:+$missing }${lib}"
        fi
    done
    printf '%s\n' "$missing"
}

has_allow_unverified_elf() {
    local extra="${1:-}" tok
    for tok in $extra; do
        if [ "$tok" = "--allow-unverified-elf" ]; then
            return 0
        fi
    done
    return 1
}

check_mali_abi_libs() {
    local official_root="$1" distro_label="$2"
    shift 2
    local lib found=false dir
    for lib in libLLVM.so.19.1 libdisplay-info.so.2; do
        found=false
        for dir in "$@"; do
            if [ -e "${official_root}${dir}/${lib}" ]; then
                found=true
                break
            fi
        done
        if [ "$found" = true ]; then
            info "[ABI 检查] ${distro_label}：已检测到 Mali 依赖 ${lib}"
        else
            info "[ABI 提示] ${distro_label}：未检测到 Debian 13 Mali 二进制依赖 ${lib}（绝不创建跨主版本假软链）；运行 Mali 隔离驱动前请提供匹配的 ABI 库。"
        fi
    done
}

cmd_init_universal_state() {
    local etc_dir="${ETC_DROIDSPACES_DIR:-/etc/droidspaces}"
    local manifest_dir="${DROIDSPACES_GPU_MANIFEST_DIR:-/usr/share/droidspaces/gpu}"
    local effective=false

    if is_universal_requested; then
        effective=true
        if [ -e "$etc_dir" ] || [ -L "$etc_dir" ]; then
            if [ ! -d "$etc_dir" ] || [ -L "$etc_dir" ]; then
                info "[提示] 保留旧版 ${etc_dir} 标记文件为 ${etc_dir}.legacy-marker"
                mv -T -- "$etc_dir" "${etc_dir}.legacy-marker"
            fi
        fi
        mkdir -p -m 0755 -- "$etc_dir" "$manifest_dir"
        cat <<'EOF' > "$etc_dir/gpu.conf"
SCHEMA=1
MODE=auto
EOF
        printf 'universal\n' > "$etc_dir/gpu-install-mode"
        chmod 0644 -- "$etc_dir/gpu.conf" "$etc_dir/gpu-install-mode"
    fi

    printf '%s\n' "$effective"
}

check_apt_installed() {
    local pkg="$1" phase="$2" status
    status="$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null || true)"
    case "$status" in
        *"install ok installed"*) ;;
        *)
            info "[错误] ${phase}官方 Mesa 依赖未安装：$pkg ($status)"
            exit 1
            ;;
    esac
}

install_universal_apt() {
    local distro_key="$1" official_root="$2" apt_hold_file="$3" apt_sim_log="$4"
    local -a base_pkgs=(libegl-mesa0 libgbm1 libgl1-mesa-dri libglx-mesa0)
    local -a extra_pkgs=(mesa-vulkan-drivers libegl1 libgl1 libgles2 libglvnd0 libvulkan1)
    local -a official_pkgs=()
    local -a post_pkgs=()
    local has_mesa_libgallium=false
    local pkg dep official_path official_owner

    info "[通用 GPU] 安装由 APT 维护的发行版官方 Mesa 与 Vulkan ICD 包 (${distro_key})..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update

    official_pkgs=("${base_pkgs[@]}")
    if [ "$distro_key" = "debian13" ]; then
        official_pkgs+=(mesa-libgallium)
        has_mesa_libgallium=true
    else
        if apt-cache show mesa-libgallium >/dev/null 2>&1; then
            official_pkgs+=(mesa-libgallium)
            has_mesa_libgallium=true
        else
            info "[提示] Ubuntu 26.04 仓库未提供 mesa-libgallium，跳过该可选元包。"
        fi
    fi
    official_pkgs+=("${extra_pkgs[@]}")

    apt-get install -y --no-install-recommends "${official_pkgs[@]}"

    if [ "${INSTALL_MALI_DRIVERS_ARG:-true}" = "true" ]; then
        if [ "$distro_key" = "debian13" ]; then
            apt-get install -y --no-install-recommends libdisplay-info2 libxcb-keysyms1 libllvm19 libudev1
        else
            local -a mali_deps=()
            for dep in libdisplay-info2 libxcb-keysyms1 libllvm19 libudev1; do
                if apt-cache show "$dep" >/dev/null 2>&1; then
                    mali_deps+=("$dep")
                else
                    info "[ABI 提示] Ubuntu 26.04 仓库缺少 Mali 依赖 ${dep}（绝不创建跨主版本假软链）。"
                fi
            done
            if ((${#mali_deps[@]} > 0)); then
                apt-get install -y --no-install-recommends "${mali_deps[@]}"
            fi
        fi
    fi

    for pkg in "${official_pkgs[@]}"; do
        check_apt_installed "$pkg" ""
    done

    if [ -e "$apt_hold_file" ] || [ -L "$apt_hold_file" ]; then
        info "[错误] 通用镜像不应设置发行版 Mesa 负优先级锁定：$apt_hold_file"
        exit 1
    fi

    for pkg in mesa-vulkan-drivers libgbm-dev mesa-va-drivers; do
        if ! apt-cache show "$pkg" >/dev/null 2>&1; then
            info "[错误] 官方仓库缺少 APT 依赖求解所需包：$pkg"
            exit 1
        fi
    done

    if ! apt-get -s install --no-install-recommends mesa-vulkan-drivers libgbm-dev mesa-va-drivers >"$apt_sim_log" 2>&1; then
        cat "$apt_sim_log" >&2
        info "[错误] 官方 Mesa 包 APT 依赖求解失败"
        exit 1
    fi
    if grep -Eq '^(Remv|Purg) ' "$apt_sim_log"; then
        cat "$apt_sim_log" >&2
        info "[错误] 官方 Mesa/dev 依赖求解计划移除软件包"
        exit 1
    fi
    rm -f "$apt_sim_log"

    post_pkgs=("${base_pkgs[@]}")
    if [ "$has_mesa_libgallium" = true ]; then
        post_pkgs+=(mesa-libgallium)
    fi
    post_pkgs+=(mesa-vulkan-drivers)
    APT_POST_PKGS=("${post_pkgs[@]}")
}

post_check_apt() {
    local official_root="$1" apt_lists_dir="$2"
    shift 2
    local pkg official_path official_owner

    for pkg in "$@"; do
        check_apt_installed "$pkg" "定制驱动安装后"
    done
    for official_path in /usr/share/vulkan/icd.d/freedreno_icd.aarch64.json /usr/lib/aarch64-linux-gnu/libvulkan_freedreno.so; do
        if [ -e "${official_root}${official_path}" ]; then
            official_owner="$(dpkg-query -S "$official_path" 2>/dev/null || true)"
            case "$official_owner" in
                mesa-vulkan-drivers:*) ;;
                *)
                    info "[错误] 官方 Mesa 文件归属异常：$official_path ($official_owner)"
                    exit 1
                    ;;
            esac
        fi
    done
    apt-get clean
    rm -rf "${apt_lists_dir:?}"/*
}

check_pacman_conf_no_holds() {
    local pacman_conf="$1" line stripped val tok
    [ -f "$pacman_conf" ] || return 0
    if grep -Fq '# BEGIN install-mesa package holds' "$pacman_conf"; then
        info "[错误] 通用镜像不应在 ${pacman_conf} 中包含 install-mesa 锁定区块"
        exit 1
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        stripped="${line%%#*}"
        case "$stripped" in
            *[Ii][Gg][Nn][Oo][Rr][Ee][Pp][Kk][Gg]*=*)
                if [[ "$stripped" =~ ^[[:space:]]*IgnorePkg[[:space:]]*=(.*)$ ]]; then
                    val="${BASH_REMATCH[1]}"
                    for tok in $val; do
                        case "$tok" in
                            mesa|mesa-*|libglvnd|vulkan*|*vulkan*)
                                info "[错误] ${pacman_conf} 的 IgnorePkg 锁定了官方图形包：$tok"
                                exit 1
                                ;;
                        esac
                    done
                fi
                ;;
        esac
    done < "$pacman_conf"
}

install_universal_arch() {
    local official_root="$1" pacman_conf="$2"
    local -a official_pkgs=(mesa libglvnd vulkan-icd-loader vulkan-swrast vulkan-freedreno)
    local -a mali_opt=()
    local pkg

    info "[通用 GPU] 安装由 pacman 维护的 Arch Linux 官方 Mesa 与 Vulkan ICD 包..."
    check_pacman_conf_no_holds "$pacman_conf"
    pacman -S --noconfirm --needed "${official_pkgs[@]}"

    if [ "${INSTALL_MALI_DRIVERS_ARG:-true}" = "true" ]; then
        pacman -S --noconfirm --needed binutils zstd
        for pkg in xcb-util-keysyms libxml2-legacy; do
            if pacman -Si "$pkg" >/dev/null 2>&1; then
                mali_opt+=("$pkg")
            else
                info "[ABI 提示] Arch 仓库未提供 ${pkg}，跳过可选兼容包。"
            fi
        done
        if ((${#mali_opt[@]} > 0)); then
            pacman -S --noconfirm --needed "${mali_opt[@]}"
        fi
        check_mali_abi_libs "$official_root" "Arch Linux" /usr/lib /usr/lib64
    fi

    for pkg in "${official_pkgs[@]}"; do
        if ! pacman -Q "$pkg" >/dev/null 2>&1; then
            info "[错误] 官方 Mesa 依赖未安装：$pkg"
            exit 1
        fi
    done
    check_pacman_conf_no_holds "$pacman_conf"
}

post_check_arch() {
    local official_root="$1" cache_dir="$2" sync_dir="$3"
    local -a official_pkgs=(mesa libglvnd vulkan-icd-loader vulkan-swrast vulkan-freedreno)
    local pkg cand owner matched_lvp=false matched_fd=false

    for pkg in "${official_pkgs[@]}"; do
        if ! pacman -Q "$pkg" >/dev/null 2>&1; then
            info "[错误] 定制驱动安装后官方 Mesa 包状态异常：$pkg"
            exit 1
        fi
    done
    for cand in /usr/share/vulkan/icd.d/lvp_icd.aarch64.json /usr/share/vulkan/icd.d/lvp_icd.json; do
        if [ -e "${official_root}${cand}" ]; then
            matched_lvp=true
            owner="$(pacman -Qo "$cand" 2>/dev/null || true)"
            case "$owner" in
                *"vulkan-swrast"*) ;;
                *)
                    info "[错误] 官方 llvmpipe ICD 文件归属异常：$cand ($owner)"
                    exit 1
                    ;;
            esac
        fi
    done
    for cand in /usr/share/vulkan/icd.d/freedreno_icd.aarch64.json /usr/share/vulkan/icd.d/freedreno_icd.json; do
        if [ -e "${official_root}${cand}" ]; then
            matched_fd=true
            owner="$(pacman -Qo "$cand" 2>/dev/null || true)"
            case "$owner" in
                *"vulkan-freedreno"*) ;;
                *)
                    info "[错误] 官方 Turnip ICD 文件归属异常：$cand ($owner)"
                    exit 1
                    ;;
            esac
        fi
    done
    if [ "$matched_lvp" = false ]; then
        info "[提示] 未发现 /usr/share/vulkan/icd.d/lvp_icd*.json，跳过 lvp 文件归属检查。"
    fi
    if [ "$matched_fd" = false ]; then
        info "[提示] 未发现 /usr/share/vulkan/icd.d/freedreno_icd*.json，跳过 freedreno 文件归属检查。"
    fi
    if ! pacman -Dk >/dev/null 2>&1; then
        info "[错误] pacman 数据库一致性检查失败 (pacman -Dk)"
        exit 1
    fi
    # 仅清理软件包缓存；保留 /var/lib/pacman/sync/* 供后续 configure-chrome 与
    # qemu-user-binfmt 的 pacman -S 使用（由 Arch.Dockerfile 最终清理阶段统一删除）。
    rm -rf "${cache_dir:?}"/*
}

check_dnf_conf_no_holds() {
    local dnf_conf="$1" line stripped val tok
    [ -f "$dnf_conf" ] || return 0
    if grep -Fq '# BEGIN install-mesa package holds' "$dnf_conf"; then
        info "[错误] 通用镜像不应在 ${dnf_conf} 中包含 install-mesa 锁定区块"
        exit 1
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        stripped="${line%%#*}"
        if [[ "$stripped" =~ ^[[:space:]]*(exclude|excludepkgs)[[:space:]]*=(.*)$ ]]; then
            val="${BASH_REMATCH[2]//,/ }"
            for tok in $val; do
                case "$tok" in
                    mesa|mesa*|*mesa*|libglvnd*|vulkan-loader*)
                        info "[错误] ${dnf_conf} 排除了官方图形包：$tok"
                        exit 1
                        ;;
                esac
            done
        fi
    done < "$dnf_conf"
}

install_universal_fedora() {
    local official_root="$1" dnf_conf="$2"
    local -a official_pkgs=(
        mesa-libEGL mesa-libGL mesa-libgbm mesa-dri-drivers mesa-vulkan-drivers
        libglvnd libglvnd-egl libglvnd-glx libglvnd-gles vulkan-loader
    )
    local -a mali_pkgs=()
    local pkg

    info "[通用 GPU] 安装由 DNF 维护的 Fedora 官方 Mesa 与 Vulkan ICD 包..."
    check_dnf_conf_no_holds "$dnf_conf"
    dnf install -y --setopt=install_weak_deps=False "${official_pkgs[@]}"

    if [ "${INSTALL_MALI_DRIVERS_ARG:-true}" = "true" ]; then
        for pkg in dpkg binutils zstd xcb-util-keysyms; do
            if dnf info "$pkg" >/dev/null 2>&1; then
                mali_pkgs+=("$pkg")
            else
                info "[ABI 提示] Fedora 仓库未提供 ${pkg}，跳过该工具/依赖。"
            fi
        done
        if ((${#mali_pkgs[@]} > 0)); then
            dnf install -y --setopt=install_weak_deps=False "${mali_pkgs[@]}"
        fi
        check_mali_abi_libs "$official_root" "Fedora" /usr/lib64 /usr/lib
    fi

    for pkg in "${official_pkgs[@]}"; do
        if ! rpm -q "$pkg" >/dev/null 2>&1; then
            info "[错误] 官方 Mesa 依赖未安装：$pkg"
            exit 1
        fi
    done
    check_dnf_conf_no_holds "$dnf_conf"
}

post_check_fedora() {
    local official_root="$1" dnf_cache_dir="$2"
    local -a official_pkgs=(
        mesa-libEGL mesa-libGL mesa-libgbm mesa-dri-drivers mesa-vulkan-drivers
        libglvnd libglvnd-egl libglvnd-glx libglvnd-gles vulkan-loader
    )
    local pkg cand owner

    for pkg in "${official_pkgs[@]}"; do
        if ! rpm -q "$pkg" >/dev/null 2>&1; then
            info "[错误] 定制驱动安装后官方 Mesa 包状态异常：$pkg"
            exit 1
        fi
    done
    for cand in \
        /usr/share/vulkan/icd.d/lvp_icd.aarch64.json \
        /usr/share/vulkan/icd.d/lvp_icd.json \
        /usr/share/vulkan/icd.d/freedreno_icd.aarch64.json \
        /usr/share/vulkan/icd.d/freedreno_icd.json; do
        if [ -e "${official_root}${cand}" ]; then
            owner="$(rpm -qf "$cand" 2>/dev/null || true)"
            case "$owner" in
                mesa-vulkan-drivers*) ;;
                *)
                    info "[错误] 官方 Mesa ICD 文件归属异常：$cand ($owner)"
                    exit 1
                    ;;
            esac
        fi
    done
    if ! rpm -V mesa-vulkan-drivers >/dev/null 2>&1; then
        info "[错误] 官方 mesa-vulkan-drivers 文件完整性校验失败 (rpm -V)"
        exit 1
    fi
    dnf clean all
    rm -rf "${dnf_cache_dir:?}"/*
}

install_isolated_drivers() {
    local install_mesa_bin="$1" manifest_dir="$2" prefix_root="$3" verify_bin="$4" system_root="$5"
    local distro_key="${6:-debian13}" official_root="${7:-$system_root}"
    local mesa_help required_providers="" mali_args mali_provider provider
    local should_install_mali=true missing_abi=""
    local -a verify_args=()

    mkdir -p -- "$manifest_dir" "$prefix_root"
    mesa_help="$("$install_mesa_bin" --help 2>&1)"

    if [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" = "true" ]; then
        case "$mesa_help" in
            *--install-adreno*)
                "$install_mesa_bin" --install-adreno --1
                ;;
            *)
                info "[错误] 当前 install-mesa 不支持 --install-adreno（通用 GPU 镜像需要隔离 Adreno 安装能力）"
                exit 1
                ;;
        esac
        if [ ! -f "$manifest_dir/adreno.manifest" ]; then
            info "[错误] 安装隔离 Adreno 后缺少 ${manifest_dir}/adreno.manifest"
            exit 1
        fi
        required_providers="adreno"
    else
        info "[提示] INSTALL_ADRENO_DRIVER_ARG=${INSTALL_ADRENO_DRIVER_ARG:-false}：跳过高通 Adreno 驱动预装。"
    fi

    case "$mesa_help" in
        *--register-software-manifest*)
            "$install_mesa_bin" --register-software-manifest
            ;;
        *)
            info "[错误] 当前 install-mesa 不支持 --register-software-manifest（ENABLE_UNIVERSAL_GPU_ARG=true 需要此能力）"
            exit 1
            ;;
    esac
    if [ ! -f "$manifest_dir/software.manifest" ]; then
        info "[错误] 缺少 ${manifest_dir}/software.manifest"
        exit 1
    fi
    required_providers="${required_providers:+$required_providers }software"

    if [ "${INSTALL_MALI_DRIVERS_ARG:-true}" = "true" ]; then
        case "$mesa_help" in
            *--install-mali*)
                mali_args="${MALI_INSTALL_ARGS:-mali-lfdevs mali-alhkxsj}"
                for mali_provider in $mali_args; do
                    case "$mali_provider" in
                        -*)
                            info "[错误] MALI_INSTALL_ARGS 只接受提供方 ID，附加参数请使用 MALI_INSTALL_EXTRA_ARGS：$mali_provider"
                            exit 1
                            ;;
                    esac
                done
                if [ "$distro_key" != "debian13" ] && ! has_allow_unverified_elf "${MALI_INSTALL_EXTRA_ARGS:-}"; then
                    missing_abi="$(find_missing_mali_abi_libs "$official_root")"
                    if [ -n "$missing_abi" ]; then
                        if [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" != "true" ]; then
                            info "[错误] ${distro_key} 缺少 Debian 13 Mali 产物必需的 ABI 共享库：${missing_abi}（绝不创建跨主版本假软链）。Mali-only 模式中止构建，绝不产出无可用 Mali 驱动的空壳镜像；如需显式跳过 ELF/ABI 校验请设置 MALI_INSTALL_EXTRA_ARGS='--allow-unverified-elf'。"
                            exit 1
                        fi
                        info "[警告] ${distro_key} 缺少 Debian 13 Mali 产物必需的 ABI 共享库：${missing_abi}（绝不创建跨主版本假软链）。当前通用 all 模式安全跳过 Mali 安装，保留完整隔离 Adreno + Software + 官方 Mesa 共存，待原生发行版 Mali 资产发布或补齐兼容库后自动启用。"
                        should_install_mali=false
                    fi
                fi
                if [ "$should_install_mali" = true ]; then
                    for mali_provider in $mali_args; do
                        # shellcheck disable=SC2086
                        "$install_mesa_bin" --install-mali "$mali_provider" ${MALI_INSTALL_EXTRA_ARGS:-}
                        if [ ! -f "$manifest_dir/${mali_provider}.manifest" ]; then
                            info "[错误] 安装 ${mali_provider} 后缺少 ${manifest_dir}/${mali_provider}.manifest"
                            exit 1
                        fi
                        required_providers="$required_providers ${mali_provider}"
                    done
                fi
                ;;
            *)
                info "[错误] 当前 install-mesa 不支持 --install-mali"
                exit 1
                ;;
        esac
    else
        info "[警告] INSTALL_MALI_DRIVERS_ARG=${INSTALL_MALI_DRIVERS_ARG:-false}：通用镜像未预装 Mali 驱动，仅包含 Adreno/software 清单；仅 Mali 设备首次选卡将无法找到硬件驱动。"
    fi

    if [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" != "true" ] && [ "${INSTALL_MALI_DRIVERS_ARG:-true}" != "true" ]; then
        info "[错误] ENABLE_mesa_ARG=true 时至少需要启用高通 Adreno 或 Mali 驱动之一。"
        exit 1
    fi

    verify_args=(--manifest-dir "$manifest_dir" --prefix-root "$prefix_root")
    if [ -n "$system_root" ]; then
        verify_args+=(--root "$system_root")
    fi
    for provider in $required_providers; do
        verify_args+=(--require-provider "$provider")
    done
    "$verify_bin" "${verify_args[@]}"
}

install_legacy_mesa() {
    local distro_key="$1" install_mesa_bin="$2"
    case "$distro_key" in
        ubuntu26)
            if [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" = "true" ]; then
                "$install_mesa_bin" --1
                if "$install_mesa_bin" --help 2>&1 | grep -q -- '--install-turnip-icd-compat'; then
                    "$install_mesa_bin" --install-turnip-icd-compat
                else
                    info "[警告] 当前 install-mesa 不支持 --install-turnip-icd-compat，旧版镜像未注册 vulkan-icd 兼容包"
                fi
            elif [ "${INSTALL_MALI_DRIVERS_ARG:-true}" = "true" ]; then
                info "[提示] Ubuntu 26.04 非通用模式跳过高通 Mesa 覆盖安装"
            fi
            ;;
        arch)
            if [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" = "true" ]; then
                "$install_mesa_bin" --1
            elif [ "${INSTALL_MALI_DRIVERS_ARG:-true}" = "true" ]; then
                info "[提示] Arch Linux 非通用模式跳过高通 Mesa 覆盖安装"
            fi
            ;;
        fedora)
            if [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" = "true" ]; then
                "$install_mesa_bin" --1
            elif [ "${INSTALL_MALI_DRIVERS_ARG:-true}" = "true" ]; then
                info "[提示] Fedora 非通用模式跳过高通 Mesa 覆盖安装"
            fi
            ;;
        *)
            if [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" = "true" ]; then
                "$install_mesa_bin" --1
            elif [ "${INSTALL_MALI_DRIVERS_ARG:-true}" = "true" ]; then
                info "[提示] ${distro_key} 非通用模式跳过高通 Mesa 覆盖安装"
            fi
            ;;
    esac
}

cmd_install() {
    if [ "${ENABLE_mesa_ARG:-}" != "true" ]; then
        info "[跳过] 未开启 Mesa 驱动安装"
        return 0
    fi

    local os_release="${OS_RELEASE_FILE:-/etc/os-release}"
    local etc_dir="${ETC_DROIDSPACES_DIR:-/etc/droidspaces}"
    local manifest_dir="${DROIDSPACES_GPU_MANIFEST_DIR:-/usr/share/droidspaces/gpu}"
    local prefix_root="${DROIDSPACES_GPU_PREFIX_ROOT:-/opt/droidspaces/gpu}"
    local install_mesa_bin="${INSTALL_MESA_BIN:-/usr/local/sbin/install-mesa}"
    local verify_bin="${VERIFY_GPU_MANIFESTS_BIN:-/usr/local/sbin/verify-gpu-manifests}"
    local system_root="${DROIDSPACES_SYSTEM_ROOT:-}"
    local official_root="${DROIDSPACES_OFFICIAL_ROOT:-$system_root}"
    local apt_hold_file="${APT_HOLD_FILE:-${system_root}/etc/apt/preferences.d/hold-anland-package}"
    local apt_lists_dir="${APT_LISTS_DIR:-${system_root}/var/lib/apt/lists}"
    local apt_sim_log="${APT_SIM_LOG:-/tmp/droidspaces-apt-sim.log}"
    local pacman_conf="${PACMAN_CONF_FILE:-${system_root}/etc/pacman.conf}"
    local pacman_cache="${PACMAN_CACHE_DIR:-${system_root}/var/cache/pacman/pkg}"
    local pacman_sync="${PACMAN_SYNC_DIR:-${system_root}/var/lib/pacman/sync}"
    local dnf_conf="${DNF_CONF_FILE:-${system_root}/etc/dnf/dnf.conf}"
    local dnf_cache="${DNF_CACHE_DIR:-${system_root}/var/cache/dnf}"

    local distro_key universal_mesa=false
    local -a APT_POST_PKGS=()
    distro_key="$(detect_distro_key "$os_release")"

    if is_universal_requested; then
        universal_mesa=true
    elif [ -z "${DISPLAY_BACKEND:-}" ] &&
         [ "${ENABLE_UNIVERSAL_GPU_ARG:-true}" = "true" ] &&
         [ "${DESKTOP:-}" != "none" ] &&
         [ -f "$etc_dir/gpu-install-mode" ] &&
         [ "$(cat "$etc_dir/gpu-install-mode")" = "universal" ]; then
        universal_mesa=true
    fi

    if [ "$universal_mesa" = true ]; then
        case "$distro_key" in
            debian13|ubuntu26)
                install_universal_apt "$distro_key" "$official_root" "$apt_hold_file" "$apt_sim_log"
                install_isolated_drivers "$install_mesa_bin" "$manifest_dir" "$prefix_root" "$verify_bin" "$system_root" "$distro_key" "$official_root"
                post_check_apt "$official_root" "$apt_lists_dir" "${APT_POST_PKGS[@]}"
                ;;
            arch)
                install_universal_arch "$official_root" "$pacman_conf"
                install_isolated_drivers "$install_mesa_bin" "$manifest_dir" "$prefix_root" "$verify_bin" "$system_root" "$distro_key" "$official_root"
                post_check_arch "$official_root" "$pacman_cache" "$pacman_sync"
                ;;
            fedora)
                install_universal_fedora "$official_root" "$dnf_conf"
                install_isolated_drivers "$install_mesa_bin" "$manifest_dir" "$prefix_root" "$verify_bin" "$system_root" "$distro_key" "$official_root"
                post_check_fedora "$official_root" "$dnf_cache"
                ;;
            *)
                die "universal GPU mode does not support target OS (${distro_key#unsupported:})"
                ;;
        esac
    else
        install_legacy_mesa "$distro_key" "$install_mesa_bin"
    fi
}

cmd_finalize() {
    local etc_dir="${ETC_DROIDSPACES_DIR:-/etc/droidspaces}"
    local state_dir="${DROIDSPACES_GPU_STATE_DIR:-/var/lib/droidspaces-gpu}"
    local run_gpu_dir="${DROIDSPACES_GPU_RUN_DIR:-/run/droidspaces-gpu}"
    local sbin_dir="${DROIDSPACES_SBIN_DIR:-/usr/local/sbin}"
    local start_share_dir="${DROIDSPACES_START_SHARE_DIR:-/usr/local/share/droidspaces/start}"
    local marker_text universal=false

    marker_text="Post-extraction fixes applied on $(date)"
    if [ -d "$etc_dir" ] && [ ! -L "$etc_dir" ]; then
        printf '%s\n' "$marker_text" > "$etc_dir/post-extraction"
        chmod 0644 -- "$etc_dir/post-extraction"
    else
        printf '%s\n' "$marker_text" > "$etc_dir"
    fi

    if is_universal_requested; then
        universal=true
    elif [ -f "$etc_dir/gpu-install-mode" ] && [ "$(cat "$etc_dir/gpu-install-mode")" = "universal" ]; then
        universal=true
    fi

    rm -f \
        "$sbin_dir/verify-gpu-manifests" \
        "$sbin_dir/install-rootfs-gpu-drivers"
    rm -rf "$start_share_dir" "$run_gpu_dir"
    rm -f \
        "$state_dir/selected.conf" \
        "$state_dir/selected.conf.prev" \
        "$state_dir"/selected.conf.candidate.* \
        "$state_dir/gpu.conf.prev" \
        "$state_dir"/*.manifest*
    if [ -d "$state_dir" ] && [ ! -L "$state_dir" ]; then
        find "$state_dir" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} + 2>/dev/null || true
    fi
    if [ "$universal" = true ]; then
        if [ "$(id -u)" -eq 0 ]; then
            install -d -m 0755 -o 1000 -g 1000 -- "$state_dir"
        else
            install -d -m 0755 -- "$state_dir"
        fi
    fi
}

main() {
    local subcmd="${1:-}"
    case "$subcmd" in
        init-universal-state) shift; cmd_init_universal_state "$@" ;;
        install) shift; cmd_install "$@" ;;
        finalize) shift; cmd_finalize "$@" ;;
        -h|--help)
            cat <<'EOF'
Usage: install-rootfs-gpu-drivers.sh <init-universal-state|install|finalize>
EOF
            ;;
        *) die "unsupported subcommand: ${subcmd:-<empty>}" ;;
    esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
