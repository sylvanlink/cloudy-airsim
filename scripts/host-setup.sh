#!/usr/bin/env bash
# 主机一次性准备（需要 root）。默认只打印计划，加 --apply 才执行。
#
# 用法:
#   scripts/host-setup.sh                 # dry-run：看要装什么
#   sudo scripts/host-setup.sh --apply    # 执行
#
# 做什么:
#   1. 安装 apt 依赖：ninja-build / vulkan-tools / libvulkan1 / python3-venv / zlib1g-dev / libgl1
#   2. 系统缺 /usr/share/vulkan/icd.d/nvidia_icd.json 时，按官方内容补一份
#      （library_path 指向 libGLX_nvidia.so.0，api_version 取保守的 1.3.0，真实版本由驱动上报）
#   3. 检查 nvidia-smi 与驱动版本
#
# 不做什么:
#   安装 / 升级 NVIDIA 驱动（与内核绑定，交给机器所有者；CUDA runfile 或发行版驱动均可）。
set -euo pipefail

APPLY=0
if [[ "${1:-}" == "--apply" ]]; then
    APPLY=1
fi

if ((APPLY)) && [[ ${EUID} -ne 0 ]]; then
    echo "需要 root：sudo $0 --apply" >&2
    exit 1
fi

echo "== 1/3 apt 依赖"
APT_PKGS=(ninja-build vulkan-tools libvulkan1 python3-venv zlib1g-dev libgl1)
missing=()
for pkg in "${APT_PKGS[@]}"; do
    if ! dpkg -s "$pkg" >/dev/null 2>&1; then
        missing+=("$pkg")
    fi
done

if ((${#missing[@]})); then
    echo "  待安装：${missing[*]}"
    if ((APPLY)); then
        apt-get update
        DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${missing[@]}"
    fi
else
    echo "  已齐：${APT_PKGS[*]}"
fi

echo "== 2/3 Vulkan ICD"
ICD=/usr/share/vulkan/icd.d/nvidia_icd.json
NV_LIB=/usr/lib/x86_64-linux-gnu/libGLX_nvidia.so.0
if [[ -f "$ICD" ]]; then
    echo "  已存在：$ICD"
elif [[ -e "$NV_LIB" ]]; then
    echo "  将写入：$ICD（library_path=libGLX_nvidia.so.0）"
    if ((APPLY)); then
        install -d /usr/share/vulkan/icd.d
        cat > "$ICD" <<'EOF'
{
    "file_format_version" : "1.0.1",
    "ICD": {
        "library_path": "libGLX_nvidia.so.0",
        "api_version" : "1.3.0"
    }
}
EOF
        chmod 644 "$ICD"
    fi
else
    echo "  ! 未找到 $NV_LIB：NVIDIA 用户态驱动未装好，先装驱动" >&2
fi

echo "== 3/3 NVIDIA 驱动"
if command -v nvidia-smi >/dev/null 2>&1 &&
    nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader 2>/dev/null |
    sed 's/^/  /'; then
    :
else
    echo "  ! nvidia-smi 不可用：驱动未就绪" >&2
fi

echo
echo "下一步（root 之外）:"
echo "  cp ops/local.env.example ops/local.env   # 按机器改路径"
echo "  scripts/host-check.sh                    # 自检"
echo "  scripts/fetch-deps.sh                    # 取 ONNX 等依赖缓存"
