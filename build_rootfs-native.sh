#!/bin/bash
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_DIR/scripts/lib/desktop-config.sh"
source "$REPO_DIR/scripts/lib/anland-build.sh"
source "$REPO_DIR/scripts/lib/rootfs-config.sh"

: "${VERSION:=dev}"
ARCH=$(uname -m)          # 获取当前系统架构
ENABLE_binfmt="false"
DESKTOP_AUTOSTART="false"
ENABLE_nosnap="false"
ENABLE_systemd257="false"
ENABLE_chrome="true"
GPU_DRIVER_INPUT="${GPU_DRIVER_ARG:-}"
ENABLE_UNIVERSAL_GPU="${ENABLE_UNIVERSAL_GPU_ARG:-true}"
INSTALL_ADRENO_DRIVER="${INSTALL_ADRENO_DRIVER_ARG:-true}"
INSTALL_MALI_DRIVERS="${INSTALL_MALI_DRIVERS_ARG:-true}"
MALI_INSTALL_ARGS_VAL="${MALI_INSTALL_ARGS:-mali-lfdevs mali-alhkxsj}"
MALI_INSTALL_EXTRA_ARGS_VAL="${MALI_INSTALL_EXTRA_ARGS:-}"
DISPLAY_BACKEND_INPUT="X11"
# 解析输入参数 (-i 指定 Dockerfile，-v 指定版本号)
while getopts "i:v:K:L:B:P:C:G:M:a:b:c:d:e:f:g:h:n:S:u:A:" opt; do
  case $opt in
    i) DOCKERFILE="$OPTARG" ;; # -i 参数赋值给 DOCKERFILE 变量
    v) VERSION="$OPTARG" ;;    # -v 参数赋值给 VERSION 变量
    K) DESKTOP_INPUT="$OPTARG"  ;;
    L) DESKTOP_AUTOSTART="$OPTARG"  ;;
    B) DISPLAY_BACKEND_INPUT="$OPTARG" ;;
    P) PulseAudio="$OPTARG"  ;;
    g) ENABLE_zh_tz="$OPTARG"  ;; # 中文支持
    a) ENABLE_binfmt="$OPTARG" ;; # -a 跨架构支持
    b) ENABLE_yj="$OPTARG" ;;
    c) ENABLE_mesa="$OPTARG" ;;
    d) ENABLE_kfgj="$OPTARG" ;;
    e) ENABLE_zip="$OPTARG" ;;
    f) ENABLE_docker="$OPTARG" ;;
    h) ENABLE_srf="$OPTARG" ;; # 输入法 fcitx5
    n) ENABLE_nosnap="$OPTARG" ;; # Ubuntu nosnap
    S) ENABLE_systemd257="$OPTARG" ;; # systemd 257 旧内核兼容
    C) ENABLE_chrome="$OPTARG" ;; # Google Chrome
    G) GPU_DRIVER_INPUT="$OPTARG" ;; # GPU 驱动组合: all | adreno(高通GPU) | mali(天玑GPU(双驱动)) | none
    M) INSTALL_MALI_DRIVERS="$OPTARG" ;; # 兼容旧参数：预装 Mali Kbase 隔离驱动
    u) USERNAME="$OPTARG" ;; # 自定义用户名
    A) LEGACY_ANLAND_INPUT="$OPTARG" ;; # 兼容旧参数
    *) echo "用法: $0 -i <target|template.Dockerfile> -K <none|KDE|'KDE mobile'|GNOME|'Anland Next'|Niri|Hyprland|Mango|Denial> [-B <x11|anland-wayland|zygone-wayland>] [-G <all|adreno|mali|none>]" ; exit 1 ;;
  esac
done

: "${USERNAME:=Gold}"
: "${ANLAND_RELEASE_REPOSITORY:=Goldzxcbug/droidspaces-package}"
: "${ANLAND_PACKAGE_REVISION:=}"

if ! DESKTOP="$(desktop_normalize "${DESKTOP_INPUT:-}")"; then
  echo "错误：-K 桌面名称无效。" >&2
  exit 1
fi
if [[ -n "${LEGACY_ANLAND_INPUT:-}" ]]; then
  case "$LEGACY_ANLAND_INPUT" in
    true) DISPLAY_BACKEND_INPUT="anland-wayland" ;;
    false) DISPLAY_BACKEND_INPUT="x11" ;;
    *) echo "错误：旧参数 -A 只支持 true 或 false。" >&2; exit 1 ;;
  esac
fi
if ! DISPLAY_BACKEND="$(display_backend_normalize "$DISPLAY_BACKEND_INPUT")"; then
  echo "错误：-B 只支持 x11、anland-wayland 或 zygone-wayland。" >&2
  exit 1
fi
case "$DESKTOP_AUTOSTART" in true|false) ;; *) echo "错误：-L 只支持 true 或 false。" >&2; exit 1 ;; esac
case "$ENABLE_systemd257" in
  true)
    case "$DESKTOP" in
      kde)
        echo "提示：systemd 257 已启用，普通 KDE 位于验证支持白名单中。"
        ;;
      none)
        DISPLAY_BACKEND="x11"
        DESKTOP_AUTOSTART="false"
        ;;
      *)
        echo "提示：systemd 257 尚不支持 $DESKTOP，强制使用 none 桌面并关闭桌面自启动。"
        DESKTOP="none"
        DISPLAY_BACKEND="x11"
        DESKTOP_AUTOSTART="false"
        ;;
    esac
    ;;
  false) ;;
  *) echo "错误：-S 只支持 true 或 false。" >&2; exit 1 ;;
esac

case "$ENABLE_chrome" in true|false) ;; *) echo "错误：-C 只支持 true 或 false。" >&2; exit 1 ;; esac
case "$ENABLE_UNIVERSAL_GPU" in true|false) ;; *) echo "错误：ENABLE_UNIVERSAL_GPU_ARG 只支持 true 或 false。" >&2; exit 1 ;; esac
case "$INSTALL_ADRENO_DRIVER" in true|false) ;; *) echo "错误：INSTALL_ADRENO_DRIVER_ARG 只支持 true 或 false。" >&2; exit 1 ;; esac
case "$INSTALL_MALI_DRIVERS" in true|false) ;; *) echo "错误：-M 只支持 true 或 false。" >&2; exit 1 ;; esac
if [[ -n "$GPU_DRIVER_INPUT" ]]; then
  case "$GPU_DRIVER_INPUT" in
    all|ALL)
      GPU_DRIVER_MODE="all"
      ENABLE_mesa="true"
      INSTALL_ADRENO_DRIVER="true"
      INSTALL_MALI_DRIVERS="true"
      ;;
    adreno|qualcomm|"高通GPU"|"Qualcomm GPU")
      GPU_DRIVER_MODE="adreno"
      ENABLE_mesa="true"
      INSTALL_ADRENO_DRIVER="true"
      INSTALL_MALI_DRIVERS="false"
      ;;
    mali|"天玑GPU(双驱动)"|"Mali GPU (Dual Drivers)")
      GPU_DRIVER_MODE="mali"
      ENABLE_mesa="true"
      INSTALL_ADRENO_DRIVER="false"
      INSTALL_MALI_DRIVERS="true"
      ;;
    none|NONE)
      GPU_DRIVER_MODE="none"
      ENABLE_mesa="false"
      INSTALL_ADRENO_DRIVER="false"
      INSTALL_MALI_DRIVERS="false"
      ;;
    *)
      echo "错误：-G 只支持 all、adreno（高通GPU）、mali（天玑GPU(双驱动)）或 none。" >&2
      exit 1
      ;;
  esac
else
  if [[ "${ENABLE_mesa:-false}" != "true" ]]; then
    GPU_DRIVER_MODE="none"
  elif [[ "$INSTALL_ADRENO_DRIVER" == "true" && "$INSTALL_MALI_DRIVERS" == "true" ]]; then
    GPU_DRIVER_MODE="all"
  elif [[ "$INSTALL_ADRENO_DRIVER" == "true" ]]; then
    GPU_DRIVER_MODE="adreno"
  else
    GPU_DRIVER_MODE="mali"
  fi
fi
if [[ "$DISPLAY_BACKEND" == x11 && ( "$DESKTOP" == kde-mobile || "$DESKTOP" == gnome || "$DESKTOP" == anland-next || \
      "$DESKTOP" == niri || "$DESKTOP" == hyprland || "$DESKTOP" == mango || "$DESKTOP" == denial ) ]]; then
  DISPLAY_BACKEND="anland-wayland"
fi
# 校验：检查是否传递了构建目标或 Dockerfile 模板文件
if [ -z "$DOCKERFILE" ]; then
    echo "错误：必须使用 -i 参数指定构建目标或模板文件。"
    exit 1
fi

resolve_target_dockerfile "$DOCKERFILE" "$REPO_DIR"
PREFIX="$RESOLVED_TARGET"
DOCKERFILE="$RESOLVED_DOCKERFILE"
FEDORA_VERSION="$RESOLVED_FEDORA_VERSION"

# 校验：检查解析后的 Dockerfile 文件在本地是否存在
if [ ! -f "$DOCKERFILE" ]; then
    echo "错误：找不到模板文件 '$DOCKERFILE'。"
    exit 1
fi

if [[ "$DISPLAY_BACKEND" == x11 && ( "$PREFIX" == Fedora-45 || "$PREFIX" == Arch ) && "$DESKTOP" == kde ]]; then
  DISPLAY_BACKEND="anland-wayland"
fi
if [[ "$DISPLAY_BACKEND" == anland-wayland || "$DISPLAY_BACKEND" == zygone-wayland ]]; then
  PulseAudio="none"
fi
ANLAND_PACKAGE_FAMILY="$(anland_package_family "$DESKTOP" "$DISPLAY_BACKEND" || true)"
ZYGONE_PACKAGE_FAMILY="$(zygone_package_family "$PREFIX" "$DESKTOP" "$DISPLAY_BACKEND" || true)"

if ! desktop_target_supported "$PREFIX" "$DESKTOP"; then
  echo "错误：$PREFIX 不支持桌面 $DESKTOP。" >&2
  exit 1
fi
if ! desktop_backend_supported "$PREFIX" "$DESKTOP" "$DISPLAY_BACKEND"; then
  echo "错误：$PREFIX 不支持 $DESKTOP/$DISPLAY_BACKEND 组合。" >&2
  exit 1
fi
if [[ "$DESKTOP" == none && "$DESKTOP_AUTOSTART" == true ]]; then
  echo "错误：桌面为 none 时不能启用桌面自启动。" >&2
  exit 1
fi

if [[ "$GPU_DRIVER_MODE" == "mali" ]] && ! { universal_gpu_target_supported "$PREFIX" && [[ "$DISPLAY_BACKEND" == "anland-wayland" && "$DESKTOP" != "none" ]]; }; then
  echo "提示：仅通用 Anland Wayland 桌面镜像（Debian 13 / Ubuntu 26.04 / Arch / Fedora 43-45）支持天玑 Mali 双驱动预装，当前目标 ($PREFIX/$DESKTOP/$DISPLAY_BACKEND) 将跳过自定义 GPU 驱动安装。" >&2
  ENABLE_mesa="false"
fi

echo "========================================================="
echo " 开始构建项目 : $PREFIX"
echo " 使用模板文件 : $DOCKERFILE"
echo " 当前构建版本 : $VERSION"
echo " 跨架构 : $ENABLE_binfmt"
echo " 容器识别部分硬件和网络：$ENABLE_yj"
echo " Ubuntu nosnap：$ENABLE_nosnap"
echo " systemd 257 旧内核兼容：$ENABLE_systemd257"
echo " 安装 Google Chrome：$ENABLE_chrome"
echo " GPU 驱动模式：$GPU_DRIVER_MODE (mesa=$ENABLE_mesa, adreno=$INSTALL_ADRENO_DRIVER, mali=$INSTALL_MALI_DRIVERS)"
echo " 桌面：$DESKTOP"
echo " 显示后端：$DISPLAY_BACKEND"
echo " 桌面自启动：$DESKTOP_AUTOSTART"
echo "========================================================="

# 为本次构建获取当前发布的 TUI 与安装器。
mkdir -p -- "$REPO_DIR/.build" || exit 1
TUI_DIR="$(mktemp -d "$REPO_DIR/.build/tui.XXXXXXXX")" || exit 1
trap 'rm -rf -- "$TUI_DIR"; rm -f -- "$TUI_DIR.lock"' EXIT
tui_args=(--output "$TUI_DIR" --source "${DROIDSPACES_TUI_SOURCE:-github}")
if universal_gpu_target_supported "$PREFIX" && [[ "$DISPLAY_BACKEND" == anland-wayland && "$DESKTOP" != none && "${ENABLE_mesa:-false}" == true ]]; then
  tui_args+=("--require-gpu=$GPU_DRIVER_MODE")
fi
if ! bash "$REPO_DIR/scripts/sync-tui.sh" "${tui_args[@]}"; then
  exit 1
fi

if [ -n "$ANLAND_PACKAGE_FAMILY" ]; then
  if ! anland_prepare_release "$ANLAND_PACKAGE_FAMILY" "$ANLAND_RELEASE_REPOSITORY" "$ANLAND_PACKAGE_REVISION"; then
    exit 1
  fi
  ANLAND_RELEASE_TAG="$ANLAND_RESOLVED_RELEASE_TAG"
  ANLAND_PACKAGE_REVISION="$ANLAND_RESOLVED_REVISION"
  echo " Anland ${ANLAND_PACKAGE_FAMILY^^} 包 Release：$ANLAND_RELEASE_REPOSITORY @ $ANLAND_RELEASE_TAG"
elif [ -n "$ZYGONE_PACKAGE_FAMILY" ]; then
  if ! zygone_prepare_release "$ZYGONE_PACKAGE_FAMILY" "$ANLAND_RELEASE_REPOSITORY" "$ANLAND_PACKAGE_REVISION"; then
    exit 1
  fi
  ANLAND_RELEASE_TAG="$ANLAND_RESOLVED_RELEASE_TAG"
  ANLAND_PACKAGE_REVISION="$ANLAND_RESOLVED_REVISION"
  echo " Zygone ${ZYGONE_PACKAGE_FAMILY^^} 包 Release：$ANLAND_RELEASE_REPOSITORY @ $ANLAND_RELEASE_TAG"
else
  ANLAND_PACKAGE_REVISION="disabled"
fi

# 1. 环境初始化（原生架构模式）
echo "确保处于原生构建环境..."
# 在原生（Native）模式下，不需要初始化 QEMU 模拟器或 binfmt 跨架构支持

# 2. 跨平台编译器（Buildx Builder）设置
# 检查是否存在名为 'droidspaces-builder' 的 buildx 构建器，如果没有则创建
if ! docker buildx inspect droidspaces-builder >/dev/null 2>&1; then
    echo "正在创建新的 buildx 构建器: droidspaces-builder"
    docker buildx create --name droidspaces-builder --driver docker-container --use
else
    echo "使用已存在的 buildx 构建器: droidspaces-builder"
    docker buildx use droidspaces-builder
fi

# 引导启动构建器，确保其处于就绪状态
docker buildx inspect --bootstrap || echo "警告: 引导失败，尝试继续执行..."

# 开启严格模式：后续任何一行命令执行失败（返回非0状态码），脚本立即熔断退出
set -e

# 3. 核心构建流程
TEMP_TAR="custom-${PREFIX}-${DESKTOP}-rootfs.tar"
if [ "$DESKTOP" = "none" ]; then
  DISPLAY_LABEL="CLI"
else
  DISPLAY_LABEL="$(display_backend_label "$DISPLAY_BACKEND")"
fi
FINAL_NAME="${PREFIX}-${DESKTOP}-${DISPLAY_LABEL}-Droidspaces-rootfs-${ARCH}-${VERSION}.tar.xz"

echo "正在运行 Docker Build (原生模式)..."




EXTRA_BUILD_ARGS=()
if [ -n "$FEDORA_VERSION" ]; then
  EXTRA_BUILD_ARGS+=(--build-arg "FEDORA_VERSION=$FEDORA_VERSION")
fi

docker buildx build \
  --build-context "droidspaces-tui=$TUI_DIR" \
  --target export \
  --output type=tar,dest="$TEMP_TAR" \
  "${EXTRA_BUILD_ARGS[@]}" \
  --build-arg DESKTOP="$DESKTOP" \
  --build-arg DESKTOP_AUTOSTART="$DESKTOP_AUTOSTART" \
  --build-arg DISPLAY_BACKEND="$DISPLAY_BACKEND" \
  --build-arg PulseAudio="$PulseAudio" \
  --build-arg ENABLE_zh_tz_ARG="$ENABLE_zh_tz" \
  --build-arg ENABLE_binfmt_ARG="$ENABLE_binfmt" \
  --build-arg ENABLE_yj_ARG="$ENABLE_yj" \
  --build-arg ENABLE_mesa_ARG="$ENABLE_mesa" \
  --build-arg ENABLE_UNIVERSAL_GPU_ARG="$ENABLE_UNIVERSAL_GPU" \
  --build-arg INSTALL_ADRENO_DRIVER_ARG="$INSTALL_ADRENO_DRIVER" \
  --build-arg INSTALL_MALI_DRIVERS_ARG="$INSTALL_MALI_DRIVERS" \
  --build-arg MALI_INSTALL_ARGS="$MALI_INSTALL_ARGS_VAL" \
  --build-arg MALI_INSTALL_EXTRA_ARGS="$MALI_INSTALL_EXTRA_ARGS_VAL" \
  --build-arg ENABLE_kfgj_ARG="$ENABLE_kfgj" \
  --build-arg ENABLE_zip_ARG="$ENABLE_zip" \
  --build-arg ENABLE_docker_ARG="$ENABLE_docker" \
  --build-arg ENABLE_srf_ARG="$ENABLE_srf" \
  --build-arg ENABLE_nosnap_ARG="$ENABLE_nosnap" \
  --build-arg ENABLE_systemd257_ARG="$ENABLE_systemd257" \
  --build-arg ENABLE_chrome_ARG="$ENABLE_chrome" \
  --build-arg ANLAND_RELEASE_REPOSITORY="$ANLAND_RELEASE_REPOSITORY" \
  --build-arg ANLAND_PACKAGE_REVISION="$ANLAND_PACKAGE_REVISION" \
  --build-arg USERNAME="$USERNAME" \
  -f "$DOCKERFILE" \
  .





echo "正在写入推荐配置并压缩构建产物..."
package_rootfs_with_config "$TEMP_TAR" "$FINAL_NAME" "$DESKTOP" "$DISPLAY_BACKEND" \
  "${PulseAudio:-none}" "${ENABLE_docker:-false}" "${ENABLE_mesa:-false}" "${ENABLE_zh_tz:-false}"

echo "========================================================="
echo " 恭喜！构建成功完成: $FINAL_NAME"
echo "========================================================="
