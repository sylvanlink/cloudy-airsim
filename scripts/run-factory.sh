#!/usr/bin/env bash
# 启动工厂环境（UE 编辑器 -game，开发态）。
# 地图仍引用旧 /Script/AirSim.AirSimGameMode；用 URL 覆盖成 ProjectAirSimGameMode。
# 用法: scripts/run-factory.sh [额外 UE 参数...]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -f "$ROOT/ops/local.env" ]]; then
    # shellcheck disable=SC1091
    source "$ROOT/ops/local.env"
fi
: "${UE_ROOT:?UE_ROOT 未设置（见 ops/local.env）}"
UE="$UE_ROOT/Engine/Binaries/Linux/UnrealEditor-Cmd"
PROJECT="$ROOT/unreal/Blocks/Blocks.uproject"
MAP="/Game/Factory/Maps/demonstration?game=/Script/ProjectAirSim.ProjectAirSimGameMode"

if [[ ! -f "$ROOT/unreal/Blocks/Content/Factory/Maps/demonstration.umap" ]]; then
    echo "缺少工厂资产：先执行 scripts/use-assets.sh --bundle factory-quadrotor" >&2
    exit 2
fi
if [[ ! -x "$UE" ]]; then
    echo "找不到 UE 编辑器：$UE" >&2
    exit 2
fi

exec "$UE" "$PROJECT" "$MAP" -game -RenderOffScreen -unattended -nosplash -NoSound "$@"
