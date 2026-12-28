#!/usr/bin/env bash
# 环境自检（不需要 root）。读 ops/local.env 与匹配的 GPU profile，检查构建 / 运行前置。
#
# 用法: scripts/host-check.sh [--profile NAME] [--fix-perms]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIX_PERMS=0

while (($#)); do
    case "$1" in
        --profile) PAS_PROFILE="${2:?--profile 需要一个名字}"; shift 2 ;;
        --fix-perms) FIX_PERMS=1; shift ;;
        -h|--help) sed -n '2,5p' "$0"; exit 0 ;;
        *) echo "未知参数：$1（见 --help）" >&2; exit 2 ;;
    esac
done
if [[ -f "$ROOT/ops/local.env" ]]; then
    # shellcheck disable=SC1091
    source "$ROOT/ops/local.env"
fi

OK=0
WARN=0
FAIL=0

ok() {
    echo "  ok   $*"
    OK=$((OK + 1))
}
warn() {
    echo "  warn $*"
    WARN=$((WARN + 1))
}
bad() {
    echo "  FAIL $*"
    FAIL=$((FAIL + 1))
}
ver_ge() { # $1 >= $2
    [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]
}

echo "== 主机"
echo "  $(uname -srm)"

GPU_NAME=""
GPU_MEM=""
GPU_DRV=""
GPU_LINE="$(nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader 2>/dev/null | head -1)"
if [[ -z "$GPU_LINE" ]]; then
    bad "nvidia-smi 不可用：驱动未就绪"
else
    IFS=',' read -r GPU_NAME GPU_MEM GPU_DRV <<<"$GPU_LINE"
    GPU_NAME="$(echo "$GPU_NAME" | xargs)"
    GPU_MEM="$(echo "$GPU_MEM" | xargs)"
    GPU_DRV="$(echo "$GPU_DRV" | xargs)"
    ok "GPU: $GPU_NAME / $GPU_MEM / driver $GPU_DRV"
fi

echo "== profile"
if [[ -z "${PAS_PROFILE:-}" && -n "$GPU_NAME" ]]; then
    case "$GPU_NAME" in
        *5090*) PAS_PROFILE=5090d-v2 ;;
        *4090*) PAS_PROFILE=4090 ;;
        *5060*) PAS_PROFILE=5060ti ;;
    esac
fi
PROFILE_FILE="$ROOT/ops/profiles/${PAS_PROFILE:-none}.env"
if [[ -n "${PAS_PROFILE:-}" && -f "$PROFILE_FILE" ]]; then
    # shellcheck disable=SC1090
    source "$PROFILE_FILE"
    ok "profile: $PAS_PROFILE（${PAS_PROFILE_NAME:-?}）"
    if [[ -n "${PAS_DRIVER_MIN:-}" && -n "$GPU_DRV" ]]; then
        if ver_ge "$GPU_DRV" "$PAS_DRIVER_MIN"; then
            ok "驱动 $GPU_DRV >= 下限 $PAS_DRIVER_MIN"
        else
            bad "驱动 $GPU_DRV < profile 下限 $PAS_DRIVER_MIN"
        fi
    fi
    mem_mb="${GPU_MEM//[!0-9]/}"
    if [[ -n "${PAS_GPU_MEM_MB_MIN:-}" && -n "$mem_mb" ]]; then
        if ((mem_mb >= PAS_GPU_MEM_MB_MIN)); then
            ok "显存 ${mem_mb} MiB >= ${PAS_GPU_MEM_MB_MIN} MiB"
        else
            warn "显存 ${mem_mb} MiB < profile 期望 ${PAS_GPU_MEM_MB_MIN} MiB（只影响运行分辨率）"
        fi
    fi
    echo "  备注：${PAS_NOTES:-—}"
else
    warn "没有匹配的 profile（PAS_PROFILE=${PAS_PROFILE:-未设置}）；驱动 / 显存下限不做检查"
fi

echo "== Vulkan"
if [[ -n "${VK_ICD_FILENAMES:-}" ]]; then
    echo "  ICD: $VK_ICD_FILENAMES"
fi
if command -v vulkaninfo >/dev/null 2>&1; then
    if VINFO="$(vulkaninfo --summary 2>/dev/null)" && grep -q "NVIDIA" <<<"$VINFO"; then
        ok "Vulkan: $(grep -m1 deviceName <<<"$VINFO" | xargs)"
    else
        bad "vulkaninfo 看不到 NVIDIA：缺 ICD（sudo scripts/host-setup.sh --apply）"
    fi
else
    warn "缺 vulkaninfo：sudo scripts/host-setup.sh --apply（或自备 ICD + 二进制）"
fi

echo "== 工具链"
if [[ -z "${UE_ROOT:-}" ]]; then
    bad "UE_ROOT 未设置（见 ops/local.env.example）"
elif [[ ! -d "$UE_ROOT" ]]; then
    bad "UE_ROOT 不存在：$UE_ROOT"
else
    ok "UE_ROOT: $UE_ROOT"
    CLANG="$(ls -d "$UE_ROOT"/Engine/Extras/ThirdPartyNotUE/SDKs/HostLinux/Linux_x64/*/x86_64-unknown-linux-gnu/bin/clang++ 2>/dev/null | head -1)"
    if [[ -n "$CLANG" && -x "$CLANG" ]]; then
        ok "clang: $("$CLANG" --version | head -1)"
    else
        bad "UE 自带 clang 未找到（UE 包不完整？）"
    fi
fi

if command -v ninja >/dev/null 2>&1; then
    NINJA_VER="$(ninja --version)"
    if ver_ge "$NINJA_VER" "1.12"; then
        ok "ninja $NINJA_VER"
    else
        warn "ninja $NINJA_VER 偏旧，建议 >= 1.12（ops/local.env 里把本地 ninja 加进 PATH）"
    fi
else
    bad "ninja 不在 PATH（sudo scripts/host-setup.sh --apply，或用本地二进制）"
fi

if command -v cmake >/dev/null 2>&1; then
    CMAKE_VER="$(cmake --version | awk 'NR==1{print $3}')"
    if ver_ge "$CMAKE_VER" "3.24"; then
        ok "cmake $CMAKE_VER"
    else
        bad "cmake $CMAKE_VER < 3.24"
    fi
else
    bad "cmake 不在 PATH"
fi

echo "== 资产与磁盘"
missing=()
for f in \
    unreal/Blocks/Content/BlocksMap.umap \
    unreal/Blocks/Plugins/Drone/Content/Quadrotor1.uasset \
    unreal/Blocks/Plugins/ProjectAirSim/Content/VehicleAdv/SUV/SuvCarPawn.uasset \
    core_sim/src/sensors/resnet18v2/resnet18-v2-7.onnx; do
    [[ -f "$ROOT/$f" ]] || missing+=("$f")
done
if ((${#missing[@]})); then
    warn "资产未装（按 BUILD.md 使用 scripts/use-assets.sh --bundle）：${missing[*]}"
else
    ok "资产已装（UE Content / SUV / onnx）"
fi

AVAIL_KB="$(df -Pk "$ROOT" | awk 'NR==2{print $4}')"
AVAIL_GB=$((AVAIL_KB / 1024 / 1024))
if ((AVAIL_GB < 30)); then
    warn "仓库所在分区剩余 ${AVAIL_GB} GB（构建 + 打包约需 10 GB）"
else
    ok "仓库分区剩余 ${AVAIL_GB} GB"
fi
if [[ -n "${UE_ROOT:-}" && ! -d "$UE_ROOT" ]]; then
    warn "UE 未解压：需要约 65 GB（30 GB zip + 65 GB 解压）"
fi

echo "== 资产目录"
if [[ -z "${CLOUDY_ASSETS_ROOT:-}" ]]; then
    warn "CLOUDY_ASSETS_ROOT 未设置（见 ops/local.env.example）"
elif [[ ! -d "$CLOUDY_ASSETS_ROOT" ]]; then
    warn "CLOUDY_ASSETS_ROOT 不存在：$CLOUDY_ASSETS_ROOT"
else
    ok "CLOUDY_ASSETS_ROOT: $CLOUDY_ASSETS_ROOT"
    assets_missing=()
    for f in \
        ue/5.7.4/Linux_Unreal_Engine_5.7.4.zip \
        deps/onnxruntime/1.12.1/onnxruntime-linux-x64-gpu-1.12.1.tgz \
        manifests/catalog.json \
        manifests/bundles/blocks-px4-four.json; do
        [[ -f "$CLOUDY_ASSETS_ROOT/$f" ]] || assets_missing+=("$f")
    done
    if ((${#assets_missing[@]})); then
        warn "缺资产文件：${assets_missing[*]}"
    else
        ok "资产目录必需文件齐全"
    fi
    pack_count="$(find "$CLOUDY_ASSETS_ROOT"/environment "$CLOUDY_ASSETS_ROOT"/shared "$CLOUDY_ASSETS_ROOT"/nodes "$CLOUDY_ASSETS_ROOT"/sensors -name '*.tar.zst' -type f 2>/dev/null | wc -l)"
    if ((pack_count >= 12)); then
        ok "资产包：$pack_count 个 .tar.zst"
    else
        warn "资产包只有 $pack_count 个（预期 >=12）"
    fi
    perm_bad=0
    while IFS= read -r _; do perm_bad=$((perm_bad + 1)); done < <(
        find "$CLOUDY_ASSETS_ROOT" -type f ! -perm -040 -print 2>/dev/null
        find "$CLOUDY_ASSETS_ROOT" -type d ! -perm -050 -print 2>/dev/null
    )
    if ((perm_bad > 0)); then
        if ((FIX_PERMS)); then
            find "$CLOUDY_ASSETS_ROOT" -type d -exec chmod 750 {} +
            find "$CLOUDY_ASSETS_ROOT" -type f -exec chmod 640 {} +
            ok "已修复 $perm_bad 个文件/目录的权限（750/640）"
        else
            warn "$perm_bad 个文件/目录组不可读；加 --fix-perms 修复"
        fi
    else
        ok "资产目录权限可读（组可读）"
    fi
fi

echo "== 端口"
if ss -lnt 2>/dev/null | awk 'NR>1{print $4}' | grep -qE ':(8989|8990)$'; then
    warn "8989 / 8990 已被占用"
else
    ok "8989 / 8990 空闲"
fi

echo
printf "结果：%d ok, %d warn, %d fail\n" "$OK" "$WARN" "$FAIL"
if ((FAIL > 0)); then
    exit 1
fi
