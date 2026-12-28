#!/usr/bin/env bash
# 从上游源码包 + SUV release 生成资产包（解到仓根即可用）。
#
# 用法: scripts/make_assets_pack.sh <源码包.tar.gz> <SUV.zip> <输出.tar.zst> [--sha256 HEX]
#
# 资产包内容（路径与上游一致）:
#   unreal/Blocks/Content/
#   unreal/Blocks/Plugins/<plugin>/Content/
#   unreal/Blocks/Plugins/ProjectAirSim/Content/VehicleAdv/SUV/（含上游 metadata）
#   core_sim/src/sensors/resnet18v2/*.onnx
#   .airsim-assets.json（包清单）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXPECTED=""
args=()

while (($#)); do
    case "$1" in
        --sha256) EXPECTED="${2:?--sha256 需要一个十六进制值}"; shift 2 ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) args+=("$1"); shift ;;
    esac
done

if ((${#args[@]} != 3)); then
    echo "用法: $0 <源码包.tar.gz> <SUV.zip> <输出.tar.zst> [--sha256 HEX]" >&2
    exit 2
fi
TARBALL="${args[0]}"; SUV="${args[1]}"; OUT="${args[2]}"

for f in "$TARBALL" "$SUV"; do
    [[ -f "$f" ]] || { echo "找不到输入文件：$f" >&2; exit 1; }
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "+ 解包上游源码"
mkdir -p "$tmp/upstream"
tar -xzf "$TARBALL" -C "$tmp/upstream" --strip-components=1

pack="$tmp/pack"
mkdir -p "$pack"

echo "+ 收集 Blocks 资产"
mkdir -p "$pack/unreal/Blocks"
cp -a "$tmp/upstream/unreal/Blocks/Content" "$pack/unreal/Blocks/"

shopt -s nullglob
for content in "$tmp/upstream"/unreal/Blocks/Plugins/*/Content; do
    plugin="$(basename "$(dirname "$content")")"
    mkdir -p "$pack/unreal/Blocks/Plugins/$plugin"
    cp -a "$content" "$pack/unreal/Blocks/Plugins/$plugin/"
done
shopt -u nullglob

echo "+ 收集 ONNX 模型"
mkdir -p "$pack/core_sim/src/sensors/resnet18v2"
cp -a "$tmp/upstream"/core_sim/src/sensors/resnet18v2/*.onnx \
      "$pack/core_sim/src/sensors/resnet18v2/"

echo "+ 安装 SUV 资产"
vehicle_dir="$pack/unreal/Blocks/Plugins/ProjectAirSim/Content/VehicleAdv"
mkdir -p "$vehicle_dir"
mkdir -p "$tmp/suv"
unzip -q "$SUV" -d "$tmp/suv"
[[ -f "$tmp/suv/SUV/SuvCarPawn.uasset" ]] || {
    echo "SUV 包结构不对：缺 SUV/SuvCarPawn.uasset" >&2
    exit 1
}
rm -rf "$vehicle_dir/SUV"
cp -a "$tmp/suv/SUV" "$vehicle_dir/SUV"
cat > "$vehicle_dir/SUV/.projectairsim-suv-assets.json" <<'EOF'
{
  "url": "https://github.com/iamaisim/ProjectAirSim/releases/download/v1.1.0/ProjectAirSim-SUV-Assets-v1.1.0.zip",
  "includesUE52": true
}
EOF

files="$(find "$pack" -type f | wc -l)"
bytes="$(du -sb "$pack" | cut -f1)"
cat > "$pack/.airsim-assets.json" <<EOF
{
  "name": "airsim-assets",
  "version": "1.1.0",
  "upstream": "iamaisim/ProjectAirSim v1.1.0",
  "created": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "files": $files,
  "bytes": $bytes
}
EOF

echo "+ 打包 $OUT（$files 个文件 / $((bytes / 1024 / 1024)) MiB）"
mkdir -p "$(dirname "$OUT")"
tar -C "$pack" --zstd -cf "$OUT" .

actual="$(sha256sum "$OUT" | awk '{print $1}')"
echo "sha256: $actual"
if [[ -n "$EXPECTED" && "$actual" != "$EXPECTED" ]]; then
    echo "sha256 与期望不一致：$EXPECTED" >&2
    exit 1
fi
