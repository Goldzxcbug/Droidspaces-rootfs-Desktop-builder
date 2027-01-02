FROM ogarcia/archlinux AS arch-base

RUN sed -i '/^#ParallelDownloads/s/^#//' /etc/pacman.conf && \
    sed -i '/NoExtract.*locale/d' /etc/pacman.conf && \
    sed -i '/NoExtract.*i18n/d' /etc/pacman.conf && \
    pacman -Sy --noconfirm archlinux-keyring glibc && \
    pacman -Su --noconfirm

# Arch Mesa 和 Hyprland Anland 的预编译包仍依赖 libdisplay-info.so.3。
FROM arch-base AS libdisplay-info3
ARG ENABLE_mesa_ARG
ARG INSTALL_ADRENO_DRIVER_ARG=true
ARG DESKTOP
ARG DISPLAY_BACKEND

RUN --mount=type=bind,source=scripts/arch/libdisplay-info3,target=/run/libdisplay-info3 <<'EOF_RUN'
    set -eu
    mkdir -p /packages
    if { [ "$ENABLE_mesa_ARG" != "true" ] || [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" != "true" ]; } && \
       { [ "$DESKTOP" != "hyprland" ] || [ "$DISPLAY_BACKEND" != "anland-wayland" ]; }; then
        exit 0
    fi

    pacman -S --noconfirm --needed base-devel meson ninja pkgconf hwdata curl ca-certificates
    work_dir=$(mktemp -d)
    cd "$work_dir"
    install -m 644 /run/libdisplay-info3/PKGBUILD PKGBUILD
    chown -R nobody:nobody "$work_dir"
    runuser -u nobody -- env PKGEXT=.pkg.tar.zst makepkg --noconfirm

    # 只将签名和公钥交给下一阶段，临时私钥随构建目录清理。
    export GNUPGHOME="$work_dir/gnupg"
    install -d -m 700 "$GNUPGHOME"
    gpg --batch --pinentry-mode loopback --passphrase '' \
        --quick-generate-key 'Droidspaces RootFS build' ed25519 sign 0
    package=/packages/libdisplay-info3.pkg.tar.zst
    install -m 644 ./*.pkg.tar.zst "$package"
    gpg --batch --detach-sign "$package"
    gpg --batch --export > /packages/signing-key.gpg
    gpg --batch --export-ownertrust > /packages/signing-key.trust
    gpgconf --kill gpg-agent
    cd /
    rm -rf "$work_dir"
EOF_RUN

FROM arch-base AS customizer

#######################################################
ARG DESKTOP
ARG DESKTOP_AUTOSTART
ARG PulseAudio
ARG ENABLE_zh_tz_ARG
ARG ENABLE_binfmt_ARG
ARG ENABLE_yj_ARG
ARG ENABLE_mesa_ARG
ARG ENABLE_UNIVERSAL_GPU_ARG=true
ARG INSTALL_ADRENO_DRIVER_ARG=true
ARG INSTALL_MALI_DRIVERS_ARG=true
ARG MALI_INSTALL_ARGS="mali-lfdevs mali-alhkxsj"
ARG MALI_INSTALL_EXTRA_ARGS=""
ARG DISPLAY_BACKEND
ARG ENABLE_kfgj_ARG
ARG ENABLE_zip_ARG
ARG ENABLE_docker_ARG
ARG ENABLE_srf_ARG
ARG ENABLE_systemd257_ARG
ARG ENABLE_chrome_ARG=true
ARG USERNAME
ARG ANLAND_RELEASE_REPOSITORY=Goldzxcbug/droidspaces-package
ARG ANLAND_PACKAGE_REVISION=unknown
######################################################

# 构建时只读挂载源码，由统一脚本安装所需文件。
RUN --mount=type=bind,source=scripts,target=/run/droidspaces-scripts \
    --mount=type=bind,from=droidspaces-tui,target=/run/droidspaces-tui \
    bash /run/droidspaces-scripts/install-rootfs-tools.sh --tui-dir /run/droidspaces-tui

RUN pacman -S --noconfirm --needed \
    # 核心工具组件
    bash jq dialog util-linux coreutils diffutils file findutils grep sed gawk curl wget ca-certificates bash-completion dbus systemd pam fastfetch logrotate \
    # 用户请求的基础开发/编辑工具
    git nano sudo \
    # 网络与 SSH 工具
    openssh net-tools iptables iputils iproute2 bind \
    # 用于系统监控的 procps 进程工具
    procps-ng \
    # 核心内核模块支持
    kmod tzdata tar && \
    /usr/local/sbin/install-desktop "$DESKTOP" && \
    if [ "$ENABLE_srf_ARG" = "true" ]; then \
        /usr/local/sbin/install-fcitx5 install "${ENABLE_zh_tz_ARG:-false}"; \
    fi && \
    ## 开发工具集成 (可选)
    if [ "$ENABLE_kfgj_ARG" = "true" ]; then \
        pacman -S --noconfirm --needed \
        base-devel cmake clang llvm python python-pip; \
    fi && \
    ## 压缩工具扩展 (可选)
    if [ "$ENABLE_zip_ARG" = "true" ]; then \
        pacman -S --noconfirm --needed \
        zip unzip p7zip bzip2 xz tar gzip; \
    fi && \
    ## docker (可选)
    if [ "$ENABLE_docker_ARG" = "true" ]; then \
        pacman -S --noconfirm --needed \
        docker docker-compose; \
    fi

# 在 Anland 和 Mesa 安装前满足旧 ABI 依赖，构建公钥仅用于本次安装。
RUN --mount=type=bind,from=libdisplay-info3,source=/packages,target=/run/arch-packages <<'EOF_RUN'
    set -eu
    package_dir=/run/arch-packages
    package="$package_dir/libdisplay-info3.pkg.tar.zst"
    if [ -f "$package" ] && ! pacman -T 'libdisplay-info.so=3-64' > /dev/null; then
        keyring=$(mktemp -d)
        trap 'rm -rf "$keyring"' EXIT
        touch "$keyring/pubring.gpg"
        gpg --homedir "$keyring" --batch --import "$package_dir/signing-key.gpg"
        gpg --homedir "$keyring" --batch --import-ownertrust "$package_dir/signing-key.trust"
        pacman --gpgdir "$keyring" -U --noconfirm "$package"
    fi
EOF_RUN

# 启用 Wayland 预编译包时从固定滚动 GitHub Release 安装对应桌面的 ARM64 包。
RUN if [ "$DISPLAY_BACKEND" = "anland-wayland" ]; then \
        echo "--> [enabled] Installing Anland $DESKTOP packages (${ANLAND_PACKAGE_REVISION})..." && \
        ANLAND_RELEASE_REPOSITORY="$ANLAND_RELEASE_REPOSITORY" \
        ANLAND_NIRI_RELEASE_REPOSITORY="$ANLAND_RELEASE_REPOSITORY" \
        /usr/local/sbin/install-anland-desktop "$DESKTOP" --1 && \
        echo "--> [enabled] Anland $DESKTOP support installed"; \
    elif [ "$DISPLAY_BACKEND" = "zygone-wayland" ] && { [ "$DESKTOP" = "mango" ] || [ "$DESKTOP" = "denial" ]; }; then \
        echo "--> [enabled] Installing Zygone $DESKTOP packages (${ANLAND_PACKAGE_REVISION})..." && \
        ANLAND_RELEASE_REPOSITORY="$ANLAND_RELEASE_REPOSITORY" \
        ZYGONE_RELEASE_REPOSITORY="$ANLAND_RELEASE_REPOSITORY" \
        /usr/local/sbin/install-zygone-compositor "$DESKTOP" --1 && \
        echo "--> [enabled] Zygone $DESKTOP support installed"; \
    fi

# 配置 Locale 与 SSH
RUN echo "en_US.UTF-8 UTF-8" > /etc/locale.gen && \
    if [ "$ENABLE_zh_tz_ARG" = "true" ]; then \
        ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime && \
        echo "zh_CN.UTF-8 UTF-8" >> /etc/locale.gen && \
        locale-gen && \
        echo "LANG=zh_CN.UTF-8" > /etc/locale.conf && \
        echo "LC_ALL=zh_CN.UTF-8" >> /etc/locale.conf; \
    else \
        locale-gen && \
        echo "LANG=en_US.UTF-8" > /etc/locale.conf && \
        echo "LC_ALL=en_US.UTF-8" >> /etc/locale.conf; \
    fi && \
    # 配置 SSH 服务（禁用 root 密码登录，但允许常规密码认证）
    mkdir -p /var/run/sshd && \
    ssh-keygen -A && \
    sed -i 's/#PermitRootLogin prohibit-password/PermitRootLogin no/' /etc/ssh/sshd_config && \
    sed -i 's/#PasswordAuthentication yes/PasswordAuthentication yes/' /etc/ssh/sshd_config && \
    # 如果容器内存在默认的 alarm 或 arch 用户，则清理
    (userdel -r alarm 2>/dev/null || true) && \
    useradd -m -s /bin/bash ${USERNAME} && echo "${USERNAME}:1234" | chpasswd && \
    systemctl enable sshd

# 为所有 Arch RootFS 安装 Droidspaces USB Manager
RUN /usr/local/sbin/install-droidspaces-usb-manager --user "${USERNAME}"

# 为 droidspaces 的 su/su -l 入口建立完整的 systemd 用户会话。
RUN for pam_file in /etc/pam.d/su /etc/pam.d/su-l; do \
        if ! grep -qE '^[[:space:]-]*session[[:space:]].*pam_systemd\.so' "$pam_file"; then \
            sed -i '/^[[:space:]]*session[[:space:]].*pam_unix\.so/a\session        optional        pam_systemd.so' "$pam_file"; \
        fi; \
    done && \
    grep -qE '^[[:space:]]*session[[:space:]].*pam_env\.so' /etc/pam.d/su-l || \
        echo 'session        required        pam_env.so' >> /etc/pam.d/su-l

# 初始化环境变量文件；桌面专属变量由对应 profile 管理。
RUN : > /etc/environment
# 音频选择
RUN if [ "$PulseAudio" = "socket" ]; then \
        echo "PULSE_SERVER=unix:/tmp/.pulse-socket" >> /etc/environment; \
    elif [ "$PulseAudio" = "tcp" ]; then \
        echo "PULSE_SERVER=tcp:127.0.0.1:4713" >> /etc/environment; \
    fi

RUN <<'EOF_ENV'
    set -eu
    if [ "${ENABLE_mesa_ARG:-}" = "true" ] && [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" = "true" ]; then
        if [ "${ENABLE_UNIVERSAL_GPU_ARG:-true}" != "true" ] || [ "${DESKTOP:-none}" = "none" ]; then
            if [ "${DISPLAY_BACKEND:-}" = "anland-wayland" ]; then
                echo 'MESA_LOADER_DRIVER_OVERRIDE=kgsl' >> /etc/environment
                echo 'GALLIUM_DRIVER=kgsl' >> /etc/environment
                echo 'FD_FORCE_KGSL=1' >> /etc/environment
            elif [ "${DISPLAY_BACKEND:-}" = "zygone-wayland" ]; then
                echo 'MESA_LOADER_DRIVER_OVERRIDE=kgsl' >> /etc/environment
                echo 'FD_FORCE_KGSL=1' >> /etc/environment
            fi
        fi
    fi
EOF_ENV

# 配置桌面会话与可选输入法
COPY scripts/start/ /tmp/droidspaces-start/
RUN <<'EOF_RUN'
    set -eu

    if [ "${ENABLE_mesa_ARG:-}" = "true" ] && [ "${INSTALL_ADRENO_DRIVER_ARG:-true}" = "true" ] && [ "${DISPLAY_BACKEND:-}" = "x11" ] && { [ "${ENABLE_UNIVERSAL_GPU_ARG:-true}" != "true" ] || [ "${DESKTOP:-none}" = "none" ]; }; then
        cat <<'EOF' >> /etc/environment
MESA_LOADER_DRIVER_OVERRIDE=kgsl
TU_DEBUG=noconform
EOF
    fi

    effective_universal_gpu="$(
        ENABLE_mesa_ARG="${ENABLE_mesa_ARG:-}" \
        DISPLAY_BACKEND="${DISPLAY_BACKEND:-}" \
        ENABLE_UNIVERSAL_GPU_ARG="${ENABLE_UNIVERSAL_GPU_ARG:-true}" \
        DESKTOP="${DESKTOP:-}" \
        /usr/local/sbin/install-rootfs-gpu-drivers init-universal-state
    )"

    echo 'export XDG_RUNTIME_DIR=/run/user/$(id -u)' >> "/home/${USERNAME:-}/.bashrc"
    ENABLE_UNIVERSAL_GPU="$effective_universal_gpu" \
        /usr/local/sbin/configure-desktop "${DESKTOP:-}" "${DISPLAY_BACKEND:-}" "${DESKTOP_AUTOSTART:-}" "${USERNAME:-}"
    rm -rf /tmp/droidspaces-start
EOF_RUN

# 下载并安装 Mesa
RUN <<'EOF_MESA'
    set -eu
    ENABLE_mesa_ARG="${ENABLE_mesa_ARG:-}" \
    DISPLAY_BACKEND="${DISPLAY_BACKEND:-}" \
    ENABLE_UNIVERSAL_GPU_ARG="${ENABLE_UNIVERSAL_GPU_ARG:-true}" \
    INSTALL_ADRENO_DRIVER_ARG="${INSTALL_ADRENO_DRIVER_ARG:-true}" \
    INSTALL_MALI_DRIVERS_ARG="${INSTALL_MALI_DRIVERS_ARG:-true}" \
    MALI_INSTALL_ARGS="${MALI_INSTALL_ARGS:-mali-lfdevs mali-alhkxsj}" \
    MALI_INSTALL_EXTRA_ARGS="${MALI_INSTALL_EXTRA_ARGS:-}" \
    ANLAND_RELEASE_REPOSITORY="${ANLAND_RELEASE_REPOSITORY:-Goldzxcbug/droidspaces-package}" \
    DESKTOP="${DESKTOP:-}" \
    /usr/local/sbin/install-rootfs-gpu-drivers install
EOF_MESA

# 安装并配置原生 ARM64 Google Chrome；可用 -C false 跳过。
RUN if [ "$ENABLE_chrome_ARG" = "true" ]; then \
        /usr/local/sbin/configure-chrome "$DESKTOP" "$DISPLAY_BACKEND"; \
    else \
        echo "--> [跳过] 未启用 Google Chrome"; \
    fi

# 为桌面镜像默认安装 Mission Center（容器与移动端 SoC 适配版，pacman 托管）
RUN if [ "$DESKTOP" != "none" ]; then \
        /usr/local/sbin/install-mission-center --1 --user "${USERNAME}"; \
    else \
        echo "--> [跳过] 无桌面镜像不默认安装 Mission Center"; \
    fi

# 修复容器内的 DHCP 网络服务配置
RUN mkdir -p /etc/systemd/network && \
    cat <<'EOF' > /etc/systemd/network/10-eth-dhcp.network
[Match]
Name=eth*

[Network]
DHCP=yes
IPv6AcceptRA=yes

[DHCPv4]
UseDNS=yes
UseDomains=yes
RouteMetric=100
EOF

# 应用 Android 运行环境兼容性修复（重点针对 Systemd 和 Udev）
RUN <<'EOF_RUN'
# --- 1. 常规兼容性修复 ---
# 建立 Android 网络权限组
grep -q '^aid_inet:' /etc/group     || echo 'aid_inet:x:3003:'    >> /etc/group
grep -q '^aid_net_raw:' /etc/group || echo 'aid_net_raw:x:3004:' >> /etc/group
grep -q '^aid_net_admin:' /etc/group || echo 'aid_net_admin:x:3005:' >> /etc/group

# 检查并创建 droidspaces-gpu 组
getent group droidspaces-gpu >/dev/null || groupadd -g 786 -r droidspaces-gpu
# 为 root 用户赋予访问 Android 硬件及网络的权限组
usermod -a -G aid_inet,aid_net_raw,input,video,tty,droidspaces-gpu root || true
usermod -a -G aid_inet,aid_net_raw,input,video,tty,wheel,droidspaces-gpu ${USERNAME} || true

# 确保 Arch 赋予 sudo 权限给 wheel 组
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

# --- 2. 针对 Systemd 的特定修复 ---
ln -sf /dev/null /etc/systemd/system/systemd-networkd-wait-online.service
ln -sf /dev/null /etc/systemd/system/systemd-journald-audit.socket

# 优化 Journald 日志配置
cat >> /etc/systemd/journald.conf << 'EOT'
[Journal]
ReadKMsg=no
Audit=no
Storage=volatile
EOT

mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/ds-logging.conf << 'EOT'
[Journal]
SystemMaxUse=200M
RuntimeMaxUse=200M
MaxRetentionSec=7day
MaxLevelStore=info
EOT

mkdir -p /etc/systemd/system/multi-user.target.wants
GUEST_SYSTEMD_PATH="/usr/lib/systemd/system"

if [ -f "$GUEST_SYSTEMD_PATH/dbus.service" ]; then
    ln -sf "$GUEST_SYSTEMD_PATH/dbus.service" "/etc/systemd/system/multi-user.target.wants/dbus.service"
fi

if [ "$ENABLE_yj_ARG" = "true" ]; then
    for service in systemd-udevd.service systemd-resolved.service systemd-networkd.service NetworkManager.service; do
        if [ -f "$GUEST_SYSTEMD_PATH/$service" ]; then
            ln -sf "$GUEST_SYSTEMD_PATH/$service" "/etc/systemd/system/multi-user.target.wants/$service"
        fi
    done
else
    for service in systemd-udevd.service systemd-resolved.service systemd-networkd.service NetworkManager.service; do
        ln -sf /dev/null "/etc/systemd/system/$service"
    done
fi

# 在 systemd-logind 中禁用电源键行为处理
mkdir -p /etc/systemd/logind.conf.d
cat > /etc/systemd/logind.conf.d/99-power-key.conf << 'EOF'
[Login]
HandlePowerKey=ignore
HandleSuspendKey=ignore
HandleHibernateKey=ignore
HandlePowerKeyLongPress=ignore
HandlePowerKeyLongPressHibernate=ignore
EOF

# 应用 udev 覆盖配置
mkdir -p /etc/systemd/system/systemd-udev-trigger.service.d
cat > /etc/systemd/system/systemd-udev-trigger.service.d/override.conf << 'EOF'
[Service]
ExecStart=
ExecStart=-/usr/bin/udevadm trigger --subsystem-match=usb --subsystem-match=block --subsystem-match=input --subsystem-match=tty --subsystem-match=net
EOF

# 针对只读文件系统路径覆盖
for unit in systemd-udevd.service systemd-udev-trigger.service systemd-udev-settle.service systemd-udevd-kernel.socket systemd-udevd-control.socket; do
    mkdir -p "/etc/systemd/system/${unit}.d"
    printf "[Unit]\nConditionPathIsReadWrite=\n" > "/etc/systemd/system/${unit}.d/99-readonly-fix.conf"
done

# 限制特定的网络服务
for unit in NetworkManager.service dhcpcd.service systemd-resolved.service systemd-networkd.service; do
    if [ -f "$GUEST_SYSTEMD_PATH/$unit" ] || [ -f "/etc/systemd/system/multi-user.target.wants/$unit" ]; then
        mkdir -p "/etc/systemd/system/${unit}.d"
        cat > "/etc/systemd/system/${unit}.d/99-netmode-limit.conf" << 'EOF'
[Service]
ExecCondition=
ExecCondition=/bin/sh -c "grep -qE 'net_mode=(nat|gateway)' /run/droidspaces/container.config"
EOF
    fi
done

# 仅在启用硬件访问时限制 udev 服务启动
for unit in systemd-udevd.service systemd-udev-trigger.service systemd-udev-settle.service; do
    if [ -f "$GUEST_SYSTEMD_PATH/$unit" ] || [ -f "/etc/systemd/system/multi-user.target.wants/$unit" ]; then
        mkdir -p "/etc/systemd/system/${unit}.d"
        cat > "/etc/systemd/system/${unit}.d/99-hwaccess-limit.conf" << 'EOF'
[Service]
ExecCondition=
ExecCondition=/bin/sh -c "grep -q 'enable_hw_access=1' /run/droidspaces/container.config"
EOF
    fi
done

# 针对 Android 环境微调日志轮转
if [ -f /etc/logrotate.conf ]; then
    sed -i 's/^#maxsize.*/maxsize 50M/' /etc/logrotate.conf
    if ! grep -q "maxsize 50M" /etc/logrotate.conf; then
        echo "maxsize 50M" >> /etc/logrotate.conf
    fi
fi

marker_text="Post-extraction fixes applied on $(date)"
if [ -d /etc/droidspaces ]; then
    printf '%s\n' "$marker_text" > /etc/droidspaces/post-extraction
    chmod 0644 /etc/droidspaces/post-extraction
else
    printf '%s\n' "$marker_text" > /etc/droidspaces
fi
EOF_RUN

# 注入 binfmt 服务脚本
COPY scripts/binfmt/qemu-binfmt-register.sh /usr/local/bin/
COPY scripts/binfmt/qemu-binfmt-register.service /etc/systemd/system/

RUN if [ "$ENABLE_binfmt_ARG" = "false" ]; then \
        rm -rf /usr/local/bin/qemu-binfmt-register.sh && \
        rm -rf /etc/systemd/system/qemu-binfmt-register.service ; \
    fi

RUN if [ "$ENABLE_binfmt_ARG" = "true" ]; then \
        chmod +x /usr/local/bin/qemu-binfmt-register.sh && \
        chmod 644 /etc/systemd/system/qemu-binfmt-register.service && \
        mkdir -p /etc/systemd/system/multi-user.target.wants && \
        ln -sf /etc/systemd/system/qemu-binfmt-register.service /etc/systemd/system/multi-user.target.wants/qemu-binfmt-register.service && \
        pacman -S --noconfirm --needed qemu-user qemu-user-binfmt && \
        rm -rf /var/cache/pacman/pkg/* /var/lib/pacman/sync/* ; \
    else \
        rm -f /usr/local/bin/qemu-binfmt-register.sh /etc/systemd/system/qemu-binfmt-register.service; \
    fi

# 可选：为 systemd 258+ 发行版构建 systemd 257 旧内核兼容运行时。
RUN if [ "$ENABLE_systemd257_ARG" = "true" ]; then \
        bash /usr/local/sbin/systemd257; \
    else \
        echo "--> [跳过] 未启用 systemd 257 旧内核兼容"; \
    fi

# 彻底清理 pacman 缓存
# 打包前删除仅用于构建的一次性脚本；TUI 和运行时脚本保留。
RUN ENABLE_mesa_ARG="${ENABLE_mesa_ARG:-}" \
    DISPLAY_BACKEND="${DISPLAY_BACKEND:-}" \
    ENABLE_UNIVERSAL_GPU_ARG="${ENABLE_UNIVERSAL_GPU_ARG:-true}" \
    DESKTOP="${DESKTOP:-}" \
    /usr/local/sbin/install-rootfs-gpu-drivers finalize && \
    rm -f \
        /usr/local/sbin/configure-chrome \
        /usr/local/sbin/configure-desktop \
        /usr/local/sbin/install-desktop \
        /usr/local/sbin/install-fcitx5 \
        /usr/local/sbin/install-anland-desktop \
        /usr/local/sbin/install-droidspaces-usb-manager \
        /usr/local/sbin/systemd257 \
        /usr/local/sbin/nosnap && \
    rm -rf /usr/local/lib/droidspaces/desktops && \
    rm -rf /var/cache/pacman/pkg/* /var/lib/pacman/sync/*
# 阶段 2：将完整的根文件系统导出到 scratch（空白层），以便外部直接提取或打包成 tarfs
FROM scratch AS export
COPY --from=customizer / /
