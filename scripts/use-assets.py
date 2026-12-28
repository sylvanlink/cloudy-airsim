#!/usr/bin/env python3
"""按 bundle 校验并解包 AirSim 资产（cloudy-assets-airsim）。

用法：
  export CLOUDY_ASSETS_ROOT=/path/to/cloudy-assets-airsim
  python3 scripts/use-assets.py --bundle blocks-px4-four
  python3 scripts/use-assets.py --bundle blocks-px4-four --check
  python3 scripts/use-assets.py --bundle blocks-rover-offroad --target /tmp/test
"""

import argparse
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load(path: Path):
    with path.open() as f:
        return json.load(f)


def resolve_packs(assets: Path, bundle: str):
    catalog = load(assets / "manifests" / "catalog.json")
    packs = {p["id"]: p for p in catalog["packs"]}
    bundle_path = assets / "manifests" / "bundles" / f"{bundle}.json"
    if not bundle_path.is_file():
        raise SystemExit(f"找不到 bundle：{bundle_path}")
    data = load(bundle_path)
    ids = [item.split("@", 1)[0] for item in data["packs"]]
    ordered = []
    seen = set()

    def add(pid: str):
        if pid in seen:
            return
        if pid not in packs:
            raise SystemExit(f"bundle 引用了 catalog 中不存在的包：{pid}")
        seen.add(pid)
        for req in packs[pid].get("requires", []):
            add(req)
        ordered.append(packs[pid])

    for pid in ids:
        add(pid)
    return ordered


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", default="", help="manifests/bundles/<name>.json")
    parser.add_argument(
        "--assets-root",
        default=os.environ.get("CLOUDY_ASSETS_ROOT", ""),
        help="资产根；默认取 CLOUDY_ASSETS_ROOT",
    )
    parser.add_argument(
        "--target",
        default=str(Path(__file__).resolve().parents[1]),
        help="解包目标（默认 cloudy-airsim 仓根）",
    )
    parser.add_argument("--check", action="store_true", help="只校验归档，不解包")
    parser.add_argument("--force", action="store_true", help="已存在 sentinel 也重新解包")
    parser.add_argument(
        "--fix-perms",
        action="store_true",
        help="把资产根目录/文件权限修为 750/640（从文件存储下载后常用）",
    )
    parser.add_argument("--list-bundles", action="store_true", help="列出可用 bundle 后退出")
    args = parser.parse_args()

    if not args.assets_root:
        raise SystemExit("请设置 CLOUDY_ASSETS_ROOT 或传 --assets-root")
    assets = Path(args.assets_root).resolve()
    if not (assets / "manifests" / "catalog.json").is_file():
        raise SystemExit(f"资产根无效（缺 manifests/catalog.json）：{assets}")

    if args.list_bundles:
        for p in sorted((assets / "manifests" / "bundles").glob("*.json")):
            print(p.stem)
        return 0

    if args.fix_perms:
        fixed = 0
        for path in [assets, *assets.rglob("*")]:
            if path.is_dir():
                path.chmod(0o750)
                fixed += 1
            elif path.is_file():
                path.chmod(0o640)
                fixed += 1
        print(f"已修复资产根权限：{fixed} 个目录/文件（750/640）")

    target = Path(args.target).resolve()
    if not args.check:
        target.mkdir(parents=True, exist_ok=True)

    if not args.bundle:
        raise SystemExit("请用 --bundle <name> 指定 bundle（--list-bundles 可查看）")
    packs = resolve_packs(assets, args.bundle)
    print(f"bundle={args.bundle} packs={len(packs)} assets={assets}")
    print(f"target={target} mode={'check' if args.check else 'install'}")

    failed = 0
    extracted = 0
    skipped = 0
    for pack in packs:
        pack_dir = assets / pack["path"]
        archive = pack_dir / pack["archive"]
        pack_json = load(pack_dir / "pack.json")
        sentinels = pack_json.get("sentinels", [])
        print(f"[{pack['id']}] {pack['archive']}")
        if not archive.is_file():
            print(f"  FAIL 缺归档：{archive}")
            failed += 1
            continue
        size = archive.stat().st_size
        if size != pack["bytes"]:
            print(f"  FAIL 大小不符：{size} != {pack['bytes']}")
            failed += 1
            continue
        digest = sha256(archive)
        if digest != pack["sha256"]:
            print(f"  FAIL sha256 不符：{digest}")
            failed += 1
            continue
        mode = archive.stat().st_mode
        if mode & 0o044 == 0:
            print("  WARN 文件只有属主可读；加 --fix-perms 或跑 scripts/host-check.sh --fix-perms")
        if args.check:
            print("  OK")
            continue

        if not args.force and sentinels and all((target / s).is_file() for s in sentinels):
            print("  SKIP 已存在 sentinels（--force 可重解）")
            skipped += 1
            continue

        members = subprocess.check_output(["tar", "-tf", str(archive)], text=True).splitlines()
        for m in members:
            if m.startswith("/") or ".." in Path(m).parts:
                raise SystemExit(f"归档含非法路径：{m}")
        subprocess.run(
            ["tar", "-C", str(target), "--zstd", "-xf", str(archive)],
            check=True,
        )
        missing = [s for s in sentinels if not (target / s).is_file()]
        if missing:
            print(f"  FAIL 解包后缺 sentinel：{missing}")
            failed += 1
            continue
        print("  OK 已解包")
        extracted += 1

    print(f"\n完成：extracted={extracted} skipped={skipped} failed={failed}")
    if not args.check:
        print("UE_ROOT / PAS_DEPS_CACHE 由 ops/local.env 提供；本脚本只装资产。")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
