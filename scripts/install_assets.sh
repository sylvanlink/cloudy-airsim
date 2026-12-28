#!/usr/bin/env bash
# 把资产包解到仓根，并校验 sha256 与关键文件。
#
# 用法: scripts/install_assets.sh <airsim-assets-*.tar.zst> [--sha256 HEX]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACK=""
EXPECTED=""

while (($#)); do
    case "$1" in
        --sha256) EXPECTED="${2:?--sha256 需要一个十六进制值}"; shift 2 ;;
        -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
        *) PACK="$1"; shift ;;
    esac
done

if [[ -z "$PACK" || ! -f "$PACK" ]]; then
    echo "用法: $0 <airsim-assets-*.tar.zst> [--sha256 HEX]" >&2
    exit 2
fi

if [[ -n "$EXPECTED" ]]; then
    actual="$(sha256sum "$PACK" | awk '{print $1}')"
    if [[ "$actual" != "$EXPECTED" ]]; then
        echo "sha256 不匹配：期望 $EXPECTED，实际 $actual" >&2
        exit 1
    fi
    echo "+ 资产包 sha256 校验通过"
fi

echo "+ 解包 $(basename "$PACK") → $ROOT"
tar --zstd -xf "$PACK" -C "$ROOT"

sentinels=(
    "unreal/Blocks/Content/BlocksMap.umap"
    "unreal/Blocks/Plugins/Drone/Content/Quadrotor1.uasset"
    "unreal/Blocks/Plugins/Rover/Content/OffroadCar/Materials/MI_OffroadCar_Main.uasset"
    "unreal/Blocks/Plugins/ProjectAirSim/Content/Blueprints/BP_Ball.uasset"
    "unreal/Blocks/Plugins/ProjectAirSim/Content/VehicleAdv/SUV/SuvCarPawn.uasset"
    "core_sim/src/sensors/resnet18v2/resnet18-v2-7.onnx"
)
missing=0
for f in "${sentinels[@]}"; do
    if [[ ! -f "$ROOT/$f" ]]; then
        echo "缺资产：$f" >&2
        missing=1
    fi
done
if ((missing)); then
    echo "资产包不完整，构建会失败；请重新生成或检查包内容。" >&2
    exit 1
fi

echo "+ 资产就绪（$(basename "$PACK")）"
