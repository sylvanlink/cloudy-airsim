#!/usr/bin/env bash
# 按 bundle 校验并解包 AirSim 资产；参数见 scripts/use-assets.py。
set -euo pipefail
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/use-assets.py" "$@"
