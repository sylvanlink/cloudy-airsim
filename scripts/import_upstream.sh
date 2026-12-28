#!/usr/bin/env bash
# 把上游 Project AirSim 源码包导入本仓。
#
# 用法: scripts/import_upstream.sh <ProjectAirSim-*.tar.gz> [--sha256 HEX]
#
# 行为: 解包到临时目录 → 按 scripts/upstream-exclude.txt 裁剪 → rsync 覆盖本仓。
#       保留 CLOUDY.md / scripts/ / deps.lock.tsv / .git / 已安装的资产目录。
#       导入后不自动提交；先看 git status / git diff，再重放本仓改动。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXCLUDES="$ROOT/scripts/upstream-exclude.txt"
TARBALL=""
EXPECTED=""

while (($#)); do
    case "$1" in
        --sha256) EXPECTED="${2:?--sha256 需要一个十六进制值}"; shift 2 ;;
        -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
        *) TARBALL="$1"; shift ;;
    esac
done

if [[ -z "$TARBALL" || ! -f "$TARBALL" ]]; then
    echo "用法: $0 <源码包.tar.gz> [--sha256 HEX]" >&2
    exit 2
fi

if [[ -n "$EXPECTED" ]]; then
    actual="$(sha256sum "$TARBALL" | awk '{print $1}')"
    if [[ "$actual" != "$EXPECTED" ]]; then
        echo "sha256 不匹配：期望 $EXPECTED，实际 $actual" >&2
        exit 1
    fi
    echo "+ 源码包 sha256 校验通过"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "+ 解包 $(basename "$TARBALL")"
mkdir -p "$tmp/src"
tar -xzf "$TARBALL" -C "$tmp/src" --strip-components=1

echo "+ 校验上游树结构"
for f in CMakeLists.txt build.sh unreal/Blocks/Blocks.uproject; do
    [[ -e "$tmp/src/$f" ]] || { echo "源码包缺少 $f" >&2; exit 1; }
done

echo "+ 按排除清单同步（$EXCLUDES）"
rsync -a --delete \
    --exclude-from="$EXCLUDES" \
    --exclude='/CLOUDY.md' \
    --exclude='/scripts/' \
    --exclude='/deps.lock.tsv' \
    --exclude='/.git/' \
    --exclude='/.airsim-assets.json' \
    "$tmp/src/" "$ROOT/"

echo "+ 完成。本仓自有文件已保留；改动请用 git status / git diff 复核。"
