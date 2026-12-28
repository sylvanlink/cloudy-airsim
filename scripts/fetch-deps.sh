#!/usr/bin/env bash
# 取构建期大文件：优先用本地 / 外部缓存，缺失才下载并按 deps.lock.tsv 校验。
#
# 用法:
#   scripts/fetch-deps.sh                 # 缺什么下什么，存进缓存并播种到构建树
#   scripts/fetch-deps.sh --check         # 只检查缓存，缺了退 1
#   scripts/fetch-deps.sh --cache DIR     # 覆盖 PAS_DEPS_CACHE
#
# 目前处理 ONNX Runtime（110 MB，GitHub 上最容易断的一个）；git 依赖仍由 CMake 克隆，
# 需要走内网镜像时见 ops/README.md 的 insteadOf 用法。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CACHE="${PAS_DEPS_CACHE:-$HOME/airsim-deps-cache}"
CHECK_ONLY=0

while (($#)); do
    case "$1" in
        --check) CHECK_ONLY=1; shift ;;
        --cache) CACHE="${2:?--cache 需要一个目录}"; shift 2 ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) echo "未知参数：$1" >&2; exit 2 ;;
    esac
done

UE_ROOT="${UE_ROOT:-}"
BUILD="${PAS_BUILD_DIR:-$ROOT/build/linux64/$(basename "${UE_ROOT:-UE_5.7.4}")/Release}"

row="$(awk -F'\t' '$1 == "onnxruntime" {print $3 "\t" $6}' "$ROOT/deps.lock.tsv")"
URL="${row%%$'\t'*}"
HASH="${row##*$'\t'}"
FILE="$(basename "$URL")"
WANT="${HASH#md5:}"

if [[ -z "$URL" || -z "$WANT" ]]; then
    echo "deps.lock.tsv 里找不到 onnxruntime 的 URL / MD5" >&2
    exit 1
fi

md5_ok() {
    [[ -f "$1" ]] && [[ "$(md5sum "$1" | awk '{print $1}')" == "$WANT" ]]
}

mkdir -p "$CACHE"
echo "缓存目录：$CACHE"
echo "目标文件：$FILE（MD5 $WANT）"

if md5_ok "$CACHE/$FILE"; then
    echo "+ 缓存命中"
else
    if ((CHECK_ONLY)); then
        echo "! 缓存缺失或校验失败：$CACHE/$FILE" >&2
        exit 1
    fi
    echo "+ 下载 $URL"
    tmp="$CACHE/$FILE.part"
    curl -L --fail --retry 30 --retry-delay 3 --retry-all-errors \
        -C - --progress-bar -o "$tmp" "$URL"
    if ! md5_ok "$tmp"; then
        echo "! MD5 不匹配：期望 $WANT，实际 $(md5sum "$tmp" | awk '{print $1}')" >&2
        exit 1
    fi
    mv "$tmp" "$CACHE/$FILE"
    echo "+ 已缓存"
fi

DEST="$BUILD/_deps/onnxruntime-download"
mkdir -p "$DEST"
cp -f "$CACHE/$FILE" "$DEST/$FILE"
echo "+ 已播种：$DEST/$FILE"

echo
echo "提示：git 依赖（9 个）由 CMake 克隆；内网镜像用法见 ops/README.md。"
