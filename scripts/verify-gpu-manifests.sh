#!/usr/bin/env bash
# Build-time verifier for isolated GPU driver manifests in universal images.
# Parses manifests with a strict KEY=VALUE allowlist; never sources or evals them.
set -euo pipefail

MANIFEST_DIR=''
PREFIX_ROOT='/opt/droidspaces/gpu'
SYSTEM_ROOT=''
REQUIRED_PROVIDERS=()

die() { printf 'verify-gpu-manifests: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: verify-gpu-manifests.sh --manifest-dir DIR [--prefix-root DIR] [--root DIR]
                               --require-provider ID [--require-provider ID ...]

Validates isolated driver manifests (adreno, mali-lfdevs, mali-alhkxsj) and
the distribution software manifest for a universal Debian 13 Rootfs image.
EOF
}

while (($# > 0)); do
    case "$1" in
        --manifest-dir|--prefix-root|--root|--require-provider)
            (($# >= 2)) && [[ -n "$2" ]] || die "$1 requires a value"
            case "$1" in
                --manifest-dir) MANIFEST_DIR="$2" ;;
                --prefix-root) PREFIX_ROOT="$2" ;;
                --root) SYSTEM_ROOT="$2" ;;
                --require-provider) REQUIRED_PROVIDERS+=("$2") ;;
            esac
            shift 2
            ;;
        -h|--help) usage; exit 0 ;;
        *) die "unsupported argument: $1" ;;
    esac
done

[[ -n "$MANIFEST_DIR" ]] || die '--manifest-dir is required'
[[ -d "$MANIFEST_DIR" && ! -L "$MANIFEST_DIR" ]] || die "manifest directory missing or is a symlink: $MANIFEST_DIR"
[[ "$PREFIX_ROOT" == /* && "$PREFIX_ROOT" != *..* ]] || die "invalid prefix root: $PREFIX_ROOT"
PREFIX_ROOT="${PREFIX_ROOT%/}"
SYSTEM_ROOT="${SYSTEM_ROOT%/}"
[[ -z "$SYSTEM_ROOT" || ( "$SYSTEM_ROOT" == /* && "$SYSTEM_ROOT" != *..* ) ]] || die "invalid system root: $SYSTEM_ROOT"
((${#REQUIRED_PROVIDERS[@]} > 0)) || die 'at least one --require-provider is required'

safe_abs_path() {
    local path="$1"
    [[ "$path" == /* ]] || return 1
    case "$path" in
        *..*|*$'\n'*|*$'\r'*|*'$'*|*'`'*|*';'*|*'|'*|*'&'*|*'<'*|*'>'*|*'\'*|*//*) return 1 ;;
    esac
}

parse_manifest() {
    local file="$1" out_var="$2"
    declare -gA "$out_var"
    local -n out_ref="$out_var"
    out_ref=()
    local allowed='SCHEMA|DRIVER_ID|GPU_FAMILY|PROVIDER|DRIVER_VERSION|ARCH|DISTRO|SOURCE_REPO|SOURCE_REF|SOURCE_SHA256|PREFIX|LIB_DIRS|DRI_DIRS|DRIRC_DIR|EGL_VENDOR_DIR|GBM_BACKENDS_PATH|ICD_PATH|ICD_LIB_PATH|RENDERERS|CAPABILITIES|STATUS'
    local line trimmed key val
    [[ -f "$file" && ! -L "$file" && -r "$file" ]] || die "manifest missing or not a regular file: $file"
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%$'\r'}"
        trimmed="${line#"${line%%[![:space:]]*}"}"
        [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
        [[ "$trimmed" =~ ^([A-Z0-9_]+)=(.*)$ ]] || die "malformed manifest line in $file"
        key="${BASH_REMATCH[1]}" val="${BASH_REMATCH[2]}"
        case "|${allowed}|" in
            *"|${key}|"*) ;;
            *) die "unknown manifest key '$key' in $file" ;;
        esac
        [[ -z "${out_ref[$key]+present}" ]] || die "duplicate manifest key '$key' in $file"
        [[ "$val" != *'"'* && "$val" != *"'"* ]] || die "quoted manifest value unsupported: $key in $file"
        out_ref["$key"]="$val"
    done < "$file"
}

verify_under_prefix() {
    local provider="$1" key="$2" value="$3" prefix="$4" part prefix_real part_real
    [[ -n "$value" ]] || return 0
    prefix_real="$(readlink -f -- "$prefix" 2>/dev/null)" || die "$provider: cannot resolve prefix: $prefix"
    [[ -n "$prefix_real" ]] || die "$provider: cannot resolve prefix: $prefix"
    local IFS=':'
    for part in $value; do
        [[ -n "$part" ]] || die "empty colon-separated path in $key for $provider"
        safe_abs_path "$part" || die "unsafe path in $key for $provider: $part"
        case "$part" in
            "$prefix"/*) ;;
            *) die "$key path for $provider escapes isolated prefix: $part (prefix $prefix)" ;;
        esac
        [[ -d "$part" ]] || die "$key path for $provider does not exist: $part"
        part_real="$(readlink -f -- "$part" 2>/dev/null)" || die "$provider: cannot resolve $key path: $part"
        [[ -n "$part_real" ]] || die "$provider: cannot resolve $key path: $part"
        case "$part_real" in
            "$prefix_real"|"$prefix_real"/*) ;;
            *) die "$key path for $provider escapes isolated prefix after resolving links: $part -> $part_real" ;;
        esac
    done
}

verify_dri_contains() {
    local provider="$1" dri_dirs="$2" needle="$3" prefix="$4" dir found=false cand cand_real prefix_real
    prefix_real="$(readlink -f -- "$prefix" 2>/dev/null)" || die "$provider: cannot resolve prefix: $prefix"
    local IFS=':'
    for dir in $dri_dirs; do
        [[ -n "$dir" ]] || continue
        cand="$dir/$needle"
        [[ -e "$cand" || -L "$cand" ]] || continue
        cand_real="$(readlink -f -- "$cand" 2>/dev/null)" || die "$provider: cannot resolve renderer library: $cand"
        [[ -n "$cand_real" && -f "$cand_real" ]] || die "$provider: renderer library is not a regular file: $cand"
        case "$cand_real" in
            "$prefix_real"/*) ;;
            *) die "$provider: renderer library escapes isolated prefix: $cand -> $cand_real" ;;
        esac
        found=true
        break
    done
    [[ "$found" == true ]] || die "$provider manifest declares renderer requiring $needle, but no DRI directory contains it"
}

verify_hardware_manifest() {
    local provider="$1" file="$MANIFEST_DIR/$1.manifest"
    declare -A M=()
    parse_manifest "$file" M
    local expected_family prefix version
    case "$provider" in
        adreno) expected_family='adreno-kgsl' ;;
        mali-lfdevs|mali-alhkxsj) expected_family='mali-kbase' ;;
        *) die "unknown hardware provider: $provider" ;;
    esac
    [[ "${M[SCHEMA]:-}" == 1 ]] || die "$provider: SCHEMA must be 1"
    [[ "${M[DRIVER_ID]:-}" == "$provider" ]] || die "$provider: DRIVER_ID mismatch: ${M[DRIVER_ID]:-}"
    [[ "${M[PROVIDER]:-}" == "$provider" ]] || die "$provider: PROVIDER mismatch: ${M[PROVIDER]:-}"
    [[ "${M[GPU_FAMILY]:-}" == "$expected_family" ]] || die "$provider: GPU_FAMILY mismatch: ${M[GPU_FAMILY]:-}"
    [[ "${M[ARCH]:-}" == arm64 || "${M[ARCH]:-}" == aarch64 ]] || die "$provider: ARCH must be arm64/aarch64: ${M[ARCH]:-}"
    version="${M[DRIVER_VERSION]:-}"
    [[ "$version" =~ ^[0-9A-Za-z][0-9A-Za-z.+:~_-]{0,63}$ ]] || die "$provider: invalid DRIVER_VERSION: $version"
    prefix="${M[PREFIX]:-}"
    safe_abs_path "$prefix" || die "$provider: invalid PREFIX: $prefix"
    [[ "$prefix" == "$PREFIX_ROOT/$provider/$version" ]] || \
        die "$provider: PREFIX must be $PREFIX_ROOT/$provider/$version, got $prefix"
    [[ -d "$prefix" && ! -L "$prefix" ]] || die "$provider: isolated prefix missing: $prefix"
    [[ "${M[STATUS]:-}" =~ ^[a-z][a-z0-9_-]{0,31}$ ]] || die "$provider: invalid STATUS"

    local key
    for key in ICD_PATH ICD_LIB_PATH; do
        safe_abs_path "${M[$key]:-}" || die "$provider: missing or unsafe $key"
        case "${M[$key]}" in
            "$prefix"/*) ;;
            *) die "$provider: $key escapes isolated prefix: ${M[$key]}" ;;
        esac
        [[ -f "${M[$key]}" && ! -L "${M[$key]}" ]] || die "$provider: $key is not a regular file: ${M[$key]}"
        local path_real prefix_real
        prefix_real="$(readlink -f -- "$prefix" 2>/dev/null)" || die "$provider: cannot resolve prefix: $prefix"
        path_real="$(readlink -f -- "${M[$key]}" 2>/dev/null)" || die "$provider: cannot resolve $key: ${M[$key]}"
        case "$path_real" in
            "$prefix_real"/*) ;;
            *) die "$provider: $key resolves outside isolated prefix: ${M[$key]} -> $path_real" ;;
        esac
    done
    for key in LIB_DIRS DRI_DIRS DRIRC_DIR EGL_VENDOR_DIR GBM_BACKENDS_PATH; do
        verify_under_prefix "$provider" "$key" "${M[$key]:-}" "$prefix"
    done
    [[ -n "${M[LIB_DIRS]:-}" ]] || die "$provider: LIB_DIRS is empty"
    [[ -n "${M[RENDERERS]:-}" && "${M[RENDERERS]}" != none ]] || die "$provider: RENDERERS is empty/none"
    [[ -n "${M[CAPABILITIES]:-}" ]] || die "$provider: CAPABILITIES is empty"

    local vulkan_only_lfdevs=false
    if [[ "$provider" == mali-lfdevs && -z "${M[DRI_DIRS]:-}" && -z "${M[EGL_VENDOR_DIR]:-}" && "${M[RENDERERS]}" == zink ]]; then
        vulkan_only_lfdevs=true
    fi

    if [[ "$vulkan_only_lfdevs" != true ]]; then
        [[ -n "${M[DRI_DIRS]:-}" ]] || die "$provider: DRI_DIRS is empty"
        local renderer
        local IFS=','
        for renderer in ${M[RENDERERS]}; do
            case "$renderer" in
                kgsl) verify_dri_contains "$provider" "${M[DRI_DIRS]}" kgsl_dri.so "$prefix" ;;
                zink) verify_dri_contains "$provider" "${M[DRI_DIRS]}" zink_dri.so "$prefix" ;;
                panfrost) verify_dri_contains "$provider" "${M[DRI_DIRS]}" panfrost_dri.so "$prefix" ;;
                *) die "$provider: unsupported renderer in manifest: $renderer" ;;
            esac
        done
        [[ -n "${M[EGL_VENDOR_DIR]:-}" ]] || die "$provider: OpenGL renderers require EGL_VENDOR_DIR"
    fi

    python3 - "${M[ICD_PATH]}" "${M[ICD_LIB_PATH]}" "$prefix" "${M[LIB_DIRS]}" "${M[EGL_VENDOR_DIR]:-}" <<'PY' || die "$provider: invalid isolated Vulkan ICD or EGL vendor configuration"
import json, os, re, sys
from pathlib import Path
icd_path, declared_lib, prefix, lib_dirs = sys.argv[1], sys.argv[2], sys.argv[3].rstrip("/"), sys.argv[4]
prefix_real = os.path.realpath(prefix)

def under_prefix(path):
    return path.startswith(prefix_real + "/")

try:
    data = json.load(open(icd_path, encoding="utf-8"))
    raw = data["ICD"]["library_path"]
    if not isinstance(raw, str) or not raw:
        raise ValueError("missing library_path")
    if raw.startswith("/"):
        resolved = raw
    elif "/" in raw:
        resolved = os.path.normpath(os.path.join(os.path.dirname(icd_path), raw))
    else:
        resolved = None
        for directory in [d for d in lib_dirs.split(":") if d]:
            candidate = os.path.join(directory, raw)
            if os.path.isfile(candidate):
                resolved = candidate
                break
        if resolved is None:
            raise SystemExit(f"library_path not found in LIB_DIRS: {raw}")
    if not os.path.isfile(resolved):
        raise SystemExit(f"library_path missing: {raw}")
    resolved_real = os.path.realpath(resolved)
    declared_real = os.path.realpath(declared_lib)
    if not under_prefix(resolved_real):
        raise SystemExit(f"library_path resolves outside prefix: {raw}")
    if not under_prefix(declared_real):
        raise SystemExit(f"ICD_LIB_PATH resolves outside prefix: {declared_lib}")
    if resolved_real != declared_real:
        raise SystemExit(
            f"ICD JSON library_path resolves to {resolved_real}, but ICD_LIB_PATH declares {declared_real}"
        )
    if not re.search(r"\.so(\.[0-9]+)*$", os.path.basename(resolved_real)):
        raise SystemExit(f"ICD library is not a versioned shared library: {resolved_real}")

    libraries = {Path(d).resolve(strict=True) for d in lib_dirs.split(":")}
    for directory in [d for d in sys.argv[5].split(":") if d]:
        records = list(Path(directory).glob("*.json"))
        if not records:
            raise SystemExit(f"no EGL vendor JSON in {directory}")
        for record in records:
            if record.is_symlink() or not record.is_file():
                raise SystemExit(f"invalid EGL vendor record: {record}")
            vendor = json.loads(record.read_text(encoding="utf-8"))
            raw = vendor["ICD"]["library_path"]
            if vendor.get("file_format_version") != "1.0.0" or not isinstance(raw, str) or not raw.startswith(prefix + "/"):
                raise SystemExit(f"invalid EGL vendor JSON: {record}")
            egl = Path(raw).resolve(strict=True)
            if (not under_prefix(str(egl)) or egl.parent not in libraries or not egl.is_file()
                    or not egl.stat().st_size or not re.fullmatch(r"libEGL_mesa\.so\.0(?:\.[0-9]+)*", egl.name)):
                raise SystemExit(f"invalid isolated EGL vendor library: {raw}")
except SystemExit:
    raise
except Exception as exc:
    raise SystemExit(str(exc))
PY
}

verify_software_manifest() {
    local file="$MANIFEST_DIR/software.manifest"
    declare -A M=()
    parse_manifest "$file" M
    [[ "${M[SCHEMA]:-}" == 1 ]] || die 'software: SCHEMA must be 1'
    [[ "${M[DRIVER_ID]:-}" == software && "${M[PROVIDER]:-}" == software ]] || die 'software: identifier mismatch'
    [[ "${M[GPU_FAMILY]:-}" == software ]] || die 'software: GPU_FAMILY must be software'
    [[ "${M[ARCH]:-}" == arm64 || "${M[ARCH]:-}" == aarch64 ]] || die 'software: ARCH must be arm64/aarch64'
    [[ "${M[PREFIX]:-}" == /usr ]] || die "software: PREFIX must be /usr, got ${M[PREFIX]:-}"
    [[ ",${M[RENDERERS]:-}," == *",llvmpipe,"* ]] || die 'software: RENDERERS must include llvmpipe'
    [[ ",${M[CAPABILITIES]:-}," == *",llvmpipe,"* || "${M[CAPABILITIES]:-}" == *software* ]] || \
        die 'software: CAPABILITIES must include software/llvmpipe'
    safe_abs_path "${M[ICD_PATH]:-}" || die 'software: missing or unsafe ICD_PATH'
    [[ "${M[ICD_PATH]}" == /usr/share/vulkan/icd.d/* || "${M[ICD_PATH]}" == /usr/lib/* || "${M[ICD_PATH]}" == /usr/lib64/* ]] || \
        die "software: ICD_PATH must be a distribution Vulkan ICD path: ${M[ICD_PATH]}"
    [[ "${M[ICD_PATH]}" == /opt/droidspaces/gpu/* ]] && die 'software: ICD_PATH must not use a custom prefix'
    local icd_real="${SYSTEM_ROOT}${M[ICD_PATH]}"
    local icd_lib_real="${SYSTEM_ROOT}${M[ICD_LIB_PATH]:-}"
    [[ -f "$icd_real" && ! -L "$icd_real" ]] || die "software: ICD_PATH missing: ${M[ICD_PATH]}"
    safe_abs_path "${M[ICD_LIB_PATH]:-}" || die 'software: missing or unsafe ICD_LIB_PATH'
    [[ "${M[ICD_LIB_PATH]}" == /usr/lib/* || "${M[ICD_LIB_PATH]}" == /usr/lib64/* || "${M[ICD_LIB_PATH]}" == /lib/* || "${M[ICD_LIB_PATH]}" == /lib64/* ]] || \
        die "software: ICD_LIB_PATH must be a distribution library path: ${M[ICD_LIB_PATH]}"
    [[ "${M[ICD_LIB_PATH]}" == /opt/droidspaces/gpu/* ]] && die 'software: ICD_LIB_PATH must not use a custom prefix'
    [[ -f "$icd_lib_real" && ! -L "$icd_lib_real" ]] || die "software: ICD_LIB_PATH missing: ${M[ICD_LIB_PATH]}"
    local software_base_real='/' real_path rel_path
    if [[ -n "$SYSTEM_ROOT" ]]; then
        software_base_real="$(readlink -f -- "$SYSTEM_ROOT" 2>/dev/null)" || die "software: cannot resolve system root: $SYSTEM_ROOT"
        [[ -n "$software_base_real" ]] || die "software: cannot resolve system root: $SYSTEM_ROOT"
    fi
    real_path="$(readlink -f -- "$icd_real" 2>/dev/null)" || die "software: cannot resolve ICD_PATH: ${M[ICD_PATH]}"
    if [[ "$software_base_real" == "/" ]]; then
        [[ "$real_path" == /* ]] || die "software: ICD_PATH resolves outside root: ${M[ICD_PATH]}"
        rel_path="${real_path#/}"
    else
        case "$real_path" in
            "$software_base_real"/*) rel_path="${real_path#"$software_base_real"/}" ;;
            *) die "software: ICD_PATH resolves outside system root: ${M[ICD_PATH]} -> $real_path" ;;
        esac
    fi
    case "$rel_path" in
        opt/droidspaces/gpu|opt/droidspaces/gpu/*) die "software: ICD_PATH resolves into custom prefix: ${M[ICD_PATH]}" ;;
    esac
    local key part
    for key in LIB_DIRS DRI_DIRS DRIRC_DIR EGL_VENDOR_DIR GBM_BACKENDS_PATH; do
        [[ -n "${M[$key]:-}" ]] || continue
        local IFS=':'
        for part in ${M[$key]}; do
            safe_abs_path "$part" || die "software: unsafe $key path: $part"
            case "$part" in
                /opt/droidspaces/gpu/*) die "software: $key must not reference custom prefix: $part" ;;
                /usr/*|/lib/*|/lib64/*|/etc/*) ;;
                *) die "software: $key has unexpected path: $part" ;;
            esac
            [[ -d "${SYSTEM_ROOT}${part}" ]] || die "software: $key path missing: $part"
            real_path="$(readlink -f -- "${SYSTEM_ROOT}${part}" 2>/dev/null)" || die "software: cannot resolve $key path: $part"
            if [[ "$software_base_real" == "/" ]]; then
                [[ "$real_path" == /* ]] || die "software: $key path resolves outside root: $part"
                rel_path="${real_path#/}"
            else
                case "$real_path" in
                    "$software_base_real"/*) rel_path="${real_path#"$software_base_real"/}" ;;
                    *) die "software: $key path resolves outside system root: $part -> $real_path" ;;
                esac
            fi
            case "$rel_path" in
                opt/droidspaces/gpu|opt/droidspaces/gpu/*) die "software: $key path resolves into custom prefix: $part" ;;
            esac
        done
    done
    python3 - "$icd_real" "${M[ICD_PATH]}" "${M[ICD_LIB_PATH]}" "$SYSTEM_ROOT" "${M[LIB_DIRS]:-}" <<'PY' || die 'software: ICD JSON library_path does not match ICD_LIB_PATH or is not a distribution library'
import json, os, re, sys
icd_path, declared_icd, declared_lib, root, lib_dirs = (
    sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4].rstrip("/"), sys.argv[5]
)
base = os.path.realpath(root) if root else "/"

def host_path(logical):
    if not logical.startswith("/"):
        raise SystemExit(f"non-absolute software path: {logical}")
    return (root + logical) if root else logical

def under_base(path):
    if base == "/":
        return path.startswith("/")
    return path == base or path.startswith(base.rstrip("/") + "/")

def is_custom_prefix(path):
    if base == "/":
        rel = path.lstrip("/")
    else:
        rel = os.path.relpath(path, base)
    return rel == "opt/droidspaces/gpu" or rel.startswith("opt/droidspaces/gpu/")

try:
    data = json.load(open(icd_path, encoding="utf-8"))
    raw = data["ICD"]["library_path"]
    if not isinstance(raw, str) or not raw:
        raise ValueError("missing library_path")
    if raw.startswith("/"):
        logical = raw
    elif "/" in raw:
        logical = os.path.normpath(os.path.join(os.path.dirname(declared_icd), raw))
    else:
        logical = None
        search = [d for d in lib_dirs.split(":") if d]
        for extra in ("/usr/lib/aarch64-linux-gnu", "/usr/lib64", "/usr/lib",
                      "/lib/aarch64-linux-gnu", "/lib64", "/lib"):
            if extra not in search:
                search.append(extra)
        for directory in search:
            candidate = os.path.join(directory, raw)
            if os.path.isfile(host_path(candidate)):
                logical = candidate
                break
        if logical is None:
            raise SystemExit(f"software ICD library_path not found in LIB_DIRS: {raw}")
    real = host_path(logical)
    if not os.path.isfile(real):
        raise SystemExit("distribution software ICD library missing")
    real_resolved = os.path.realpath(real)
    declared_real = os.path.realpath(host_path(declared_lib))
    if not under_base(real_resolved) or is_custom_prefix(real_resolved):
        raise SystemExit(f"software ICD library resolves outside root or into custom prefix: {raw}")
    if not under_base(declared_real) or is_custom_prefix(declared_real):
        raise SystemExit(f"software ICD_LIB_PATH resolves outside root or into custom prefix: {declared_lib}")
    if real_resolved != declared_real:
        raise SystemExit(
            f"software ICD JSON library_path resolves to {real_resolved}, but ICD_LIB_PATH declares {declared_real}"
        )
    if not re.search(r"\.so(\.[0-9]+)*$", os.path.basename(real_resolved)):
        raise SystemExit(f"software ICD library is not a versioned shared library: {real_resolved}")
except SystemExit:
    raise
except Exception as exc:
    raise SystemExit(str(exc))
PY
}

for provider in "${REQUIRED_PROVIDERS[@]}"; do
    case "$provider" in
        software) verify_software_manifest ;;
        adreno|mali-lfdevs|mali-alhkxsj) verify_hardware_manifest "$provider" ;;
        *) die "unsupported required provider: $provider" ;;
    esac
done
printf 'Verified GPU manifests: %s\n' "${REQUIRED_PROVIDERS[*]}"
