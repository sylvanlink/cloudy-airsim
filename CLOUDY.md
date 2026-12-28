# cloudy-airsim

> id: cloudy-airsim
> type: guide
> status: draft
> owner: AirSim 平台
> scope: Project AirSim v1.1.0 源码导入仓：基线、外置引擎与资产、构建与二次开发约定
> updated: 2026-12-28
> summary: Project AirSim v1.1.0 的源码导入；UE、UE 资产、模型权重与构建缓存不入 Git，由外部资产目录提供。
> related: [依赖锁](deps.lock.tsv) · [从零构建指南](BUILD.md) · [环境档案](ops/README.md) · [导入脚本](scripts/import_upstream.sh)

> Project AirSim v1.1.0 的源码导入仓。

## 这个仓库是什么

本仓根目录是 **Project AirSim v1.1.0 的源码树**（导入时按排除清单裁剪）。上游 `README.md` / `docs/` 保持原样；本仓的基线、排除清单、资产与构建约定在本文件与 [BUILD.md](BUILD.md)。

本仓只放实现、构建与依赖脚本。

## 定位

| 项 | 内容 |
| --- | --- |
| 仓库类型 | 实现仓（上游源码导入） |
| 平台 | AirSim（UxV / UGV 集群仿真） |
| 技术基础 | Project AirSim v1.1.0 源码导入（MIT） |

## 基线与体积

| 项 | 值 |
| --- | --- |
| 上游 | `iamaisim/ProjectAirSim` |
| 版本 | **v1.1.0**（commit `be18449c8305641a6bf0d6061f8fd7f405371354`，2026-09-24） |
| 源码包 | `ProjectAirSim-1.1.0.tar.gz`（617 MB），sha256 `4aab78d61a060686082dde99feceaf4a28cfabd5355829b861b6f1f60f4f8c3d` |
| 完整树 | 713.9 MB / 2,033 文件 |
| 本仓 | **98.1 MB**（上游源码 1,795 文件 + 本仓脚本 / 档案）；最大单文件 13.6 MB |
| 导入方式 | `scripts/import_upstream.sh`；见「排除清单」 |

### 排除清单

| 路径 | 体积 | 去处 |
| --- | --- | --- |
| `unreal/Blocks/Content/` | 7.2 MB | 资产包 |
| `unreal/Blocks/Plugins/*/Content/` | 526.3 MB | 资产包 |
| `core_sim/src/sensors/resnet18v2/*.onnx` | 82.4 MB | 资产包 |
| `unreal/Blocks/Plugins/ProjectAirSim/Content/VehicleAdv/SUV/` | 上游 release | 资产包 |

排除清单的正本：`scripts/upstream-exclude.txt`。

## 引擎与资产（不进 Git）

| 项 | 版本 | 体积 | 提供方式 | 校验 |
| --- | --- | --- | --- | --- |
| UE 引擎 | 5.7.4 | zip 30.0 GB / 解压 65 GB | 资产目录 `ue/5.7.4/` | zip sha256 `3fa1e8d2573afb7e8d297fdccc70e5aa8fdfec6c9696b8ee937253e05e0eb9cb`；解压后 268,659 文件 |
| 资产包 | 15 包（版本见资产目录 `manifests/catalog.json`） | 归档 3.65 GiB | 资产目录；`scripts/use-assets.sh --bundle <name>` | 每包 `pack.json` + `SHA256SUMS` |
| 构建依赖 | 见 `deps.lock.tsv` | 首次约 730 MB | CMake 构建时获取；ONNX Runtime 优先由资产目录 `deps/onnxruntime/1.12.1/` 提供 | tag + commit |

- 资产包解到仓根的上游原路径，由 `.gitignore` 屏蔽；装完 `git status` 应保持干净。
- 缺资产时 `scripts/use-assets.sh` 与构建脚本显式失败。旧整包入口 `scripts/install_assets.sh` 仍保留，但默认流程使用拆包 bundle。
- 构建 / 运行前置：`UE_ROOT`、Ninja ≥1.12、Vulkan；完整主机依赖、PX4 与网络条件见 [BUILD.md](BUILD.md)。

## 环境与主机脚本

环境分三层（详见 [ops/README.md](ops/README.md)）：仓内只放文本，UE / 资产 / 依赖缓存放外部目录，机器路径放 `ops/local.env`（已 ignore）。GPU profile 在 `ops/profiles/`，`host-check.sh` 会按 GPU 匹配已知 profile。

| 脚本 | 作用 | 权限 |
| --- | --- | --- |
| `scripts/host-setup.sh` | apt 依赖 + 补 Vulkan ICD；默认 dry-run | root（`--apply`） |
| `scripts/host-check.sh` | GPU / 驱动 / Vulkan / UE / Ninja / 资产 / 端口自检 | 普通用户 |
| `scripts/use-assets.sh` | 按 bundle 校验并解包资产 | 普通用户 |
| `scripts/fetch-deps.sh` | 从 `PAS_DEPS_CACHE` 播种 ONNX，缺失才下载并校验 | 普通用户 |

换机步骤见 [ops/README.md](ops/README.md)；完整从零构建见 [BUILD.md](BUILD.md)。

## 构建约定

- **构建一次、长期复用**：`build/`、`_deps/`、`packages/`、venv 留在运行机器，不入库。
- 首次构建顺序：`scripts/host-setup.sh` → `scripts/host-check.sh` → `scripts/use-assets.sh --bundle <name>`
  → `scripts/fetch-deps.sh` → `./build.sh simlibs_release` → `./build.sh package_blocks_development`。
  PX4、ROS 2 bridge 与 Python 客户端见 [BUILD.md](BUILD.md)。
- 依赖按 `deps.lock.tsv` 预取 / 校验；升级 UE 或上游版本时统一替换基线并复核本仓改动。
- 构建产物不发布；构建 / 运行所需的 UE、资产与依赖版本以本仓基线、资产目录和 `deps.lock.tsv` 为准。

## 二次开发规矩

- **优先新增，不改上游**；必须改上游时记录原因、涉及文件、验证结果与撤销条件。
- **升级整体覆盖**：`scripts/import_upstream.sh` 导入新源码包 → `git diff` 复核 → 重放本仓改动。
- 接口变更需明确兼容影响。
- 资产、模型权重、构建缓存**不进 Git**；不把 `_deps/` / `build/` / `packages/` 提交上来。

## 相对上游的改动

相对 Project AirSim v1.1.0，本仓包含以下实现改动；重新导入上游版本后需复核并重放。

| 文件 / 目录 | 改动 |
| --- | --- |
| `ros/.../projectairsim_ros2_cpp_node.cpp` | 控制服务 / action 的 y、z 入参取反 |
| `physics/src/fast_physics.cpp` | 落地锁存按竖直力分量判据；grounded 时允许 yaw 积分 |
| ROS bridge + C++ Rover 客户端 | UGV 路径服务按机器人类型路由到 Rover；Rover 增加 `MoveOnPathAsync` |
| `core_sim/...` + bridge | fast-physics 带轮机器人识别为 `rover` |
| ROS bridge | 按 `vehicle_names` 逐车创建服务与 action，支持一次控制多车 |

## 验证状态（2026-12-13）

在 Ubuntu 24.04 + RTX 5090 D v2 环境，从本仓 + 资产包跑通：

- SimLibs Release：**207/207**，约 9 min（含依赖下载与 openssl 子模块）；
- Blocks Development：**1.8 GB**，BuildCookRun 163 s，`BUILD SUCCESSFUL`；
- 离屏启动：`Blocks.sh -RenderOffScreen`，8989 / 8990 监听，GPU 约 1.4 GB；
- 客户端冒烟：`arm → takeoff → move → land` 17 s，Chase 1280×720、下行 400×225、深度 float16。

环境变量、耗时与注意事项见 [BUILD.md](BUILD.md)；构建产物（`build/` 2.5 GB、`packages/` 1.8 GB、SimLibs 554 MB、
`Saved/` 3.1 GB）不入库。

## 许可

- 上游 Project AirSim 以 **MIT** 发布，保留上游 `LICENSE`。
- UE 引擎与 Epic 资产按 Epic EULA，不随仓分发。
- Factory_ue5 / DriveableMarsRover 资产的来源与再分发权限已确认（2026-12-28）；其余资产和依赖的许可见资产目录的 `README.md`。
- 公开发布或再分发前，确认适用的 UE / 第三方资产许可。

## 导航

- [BUILD.md](BUILD.md) — 从零构建指南：主机依赖、资产、网络镜像、PX4、ROS 2
- [ops/README.md](ops/README.md) — 环境分层、GPU profile、场景与环境记录
- `deps.lock.tsv` — 构建依赖锁定
- `scripts/` — 导入、资产、主机准备、依赖缓存
