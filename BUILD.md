# 从零构建指南

> id: cloudy-airsim-build
> type: guide
> status: draft
> owner: AirSim 平台
> scope: 在 Ubuntu 24.04 上从空主机构建 Project AirSim v1.1.0 + UE 5.7.4 平台
> updated: 2026-12-28
> summary: 从空主机到可运行 Project AirSim / UE 5.7.4 的构建步骤，覆盖主机依赖、资产解包、网络依赖与镜像、SimLibs / Blocks、ROS 2 bridge、PX4 SITL 与 Python 客户端。
> tldr: 按 Ubuntu 24.04 准备系统工具链、NVIDIA 驱动与磁盘，配置 UE_ROOT 和资产根后用 use-assets.sh 解包资产。构建期 CMake 会从网络获取多个依赖，受限网络需要准备 Git / apt / PyPI 镜像；ONNX Runtime 已随资产目录提供缓存。资产目录里的 PX4 源码快照不含 .git，构建 PX4 需用官方 git 方式获取 v1.16.1。之后依次构建 SimLibs、Blocks、ROS 2 bridge，验证 Python 客户端与 PX4 SITL。
> related: [CLOUDY.md](CLOUDY.md) · [环境档案](ops/README.md) · [依赖锁](deps.lock.tsv)

## 1. 输入与版本

- 本仓：Project AirSim v1.1.0 源码、构建脚本与场景文件。
- 资产目录（环境变量 `CLOUDY_ASSETS_ROOT`）：UE 5.7.4 zip、15 个资产包、PX4 1.16.1 源码快照、ONNX Runtime 1.12.1 与 manifest。
- 版本：Project AirSim v1.1.0 · UE 5.7.4 · PX4 1.16.1 · ROS 2 Jazzy · Ubuntu 24.04 LTS x86_64。
- 平台在 Ubuntu 24.04 上构建验证；其他版本需另做验证。

## 2. 主机要求

### 2.1 硬件

- NVIDIA GPU 与驱动；Blocks 运行需要可用 Vulkan（`vulkaninfo --summary` 能看到 NVIDIA）。
- GPU profile 在 `ops/profiles/`，`scripts/host-check.sh` 会按 GPU 匹配。已收录配置：

| GPU | 显存 | 驱动下限 | 状态 |
| --- | --- | --- | --- |
| RTX 5090 D v2 | 24 GB | 570 | 实测通过 |
| RTX 5060 Ti | 16 GB | 570 | 实测通过 |
| RTX 4090 | 24 GB | 535 | 模板，未实测 |

- 已通过构建验证的主机规格包括 16 核 / 60 GB 与 20 核 / 30 GB。
- 磁盘：资产目录约 34 GiB；UE zip 约 30 GB，解压后约 65 GB；资产解包、构建、打包与 `Saved/` 另需十余 GB。建议可用空间不少于 150 GB。

### 2.2 系统软件

```bash
sudo apt update
sudo apt install -y \
  build-essential cmake ninja-build rsync git wget curl unzip zstd pkg-config \
  libvulkan1 vulkan-tools libegl1 libxext6 \
  libnss3 libxrandr2 libxinerama1 libxcursor1 libxi6 \
  libsm6 libice6 libfontconfig1 libfreetype6 zlib1g-dev libgl1 \
  python3 python3-venv python3-dev python3-pip \
  software-properties-common gnupg lsb-release ca-certificates
```

- CMake ≥ 3.24、Ninja ≥ 1.12；UE 使用自带 clang，不要求系统 clang。
- Ubuntu 24.04 的 `ninja-build` 可能低于 1.12；`scripts/host-check.sh` 会检查。低于要求时安装 Ninja ≥ 1.12 的二进制并加入 `PATH`。
- `scripts/host-setup.sh` 默认只打印计划，`sudo scripts/host-setup.sh --apply` 可补齐 Vulkan ICD 与脚本中列出的部分系统包；系统包以本节清单为准。
- NVIDIA 驱动由主机侧安装，本指南不包含驱动安装。

## 3. 目录与环境变量

1. 取得本仓与资产目录；目录建议按机器放在固定位置。
2. 复制配置并按实际路径修改：

```bash
cp ops/local.env.example ops/local.env
$EDITOR ops/local.env
source ops/local.env
```

`ops/local.env` 中至少确认：

```bash
export CLOUDY_ASSETS_ROOT=/path/to/cloudy-assets-airsim
export CLOUDY_UE_ROOT=/path/to/cloudy-ue-5.7.4/UE_5.7.4
export UE_ROOT=$CLOUDY_UE_ROOT
export PAS_DEPS_CACHE=$CLOUDY_ASSETS_ROOT/deps/onnxruntime/1.12.1
```

3. 解压 UE 引擎（不要放进资产目录）：

```bash
mkdir -p /path/to/cloudy-ue-5.7.4
unzip -q "$CLOUDY_ASSETS_ROOT/ue/5.7.4/Linux_Unreal_Engine_5.7.4.zip" \
  -d /path/to/cloudy-ue-5.7.4
```

- `PAS_PROFILE` 可留空让 `host-check.sh` 按 GPU 自动匹配，也可显式指定 profile 名。
- `ops/local.env` 已 gitignore，路径配置不进入 Git。

## 4. 解包资产

在仓库根目录执行：

```bash
scripts/host-check.sh --fix-perms
scripts/use-assets.sh --bundle blocks-all
scripts/use-assets.sh --bundle factory-quadrotor
```

- `blocks-all` 安装 Blocks 场景、各机型、公共资产与传感器权重；`blocks-px4-four` 是 PX4 四机所需的最小组合。
- Factory 场景使用 `factory-quadrotor`、`factory-miniquad`、`factory-mars-rover` 等 bundle；完整列表在资产目录的 `manifests/bundles/` 与 README。
- 只校验归档不解包：`scripts/use-assets.sh --bundle <name> --check`。
- 旧整包入口 `scripts/install_assets.sh` 仍保留，但当前资产是拆包结构，使用 `use-assets.sh`。

## 5. 网络依赖与镜像

构建期依赖按以下方式获取：

| 依赖 | 来源 | 说明 |
| --- | --- | --- |
| ONNX Runtime 1.12.1 | 资产目录 `deps/onnxruntime/1.12.1/` | `scripts/fetch-deps.sh` 优先使用 `PAS_DEPS_CACHE` |
| 9 个 Git 依赖 | GitHub | 由 CMake 在构建时克隆，清单见 `deps.lock.tsv` |
| nlohmann-json 单头 | `raw.githubusercontent.com` | CMake 构建时下载 |
| 系统包 / ROS 2 Jazzy + MAVROS | apt / packages.ros.org | `scripts/install-ros2-jazzy.sh` 安装 ROS 2 与 MAVROS |
| PX4 1.16.1 | GitHub | 需用 git 获取源码后构建，见 §9 |
| Python 依赖 | PyPI | PX4 与 Python 客户端 |

- `deps.lock.tsv` 列出 9 个 Git 依赖：jsbsim、nng、assimp、msgpack-c、eigen、googletest、tinygltf、zlib、openssl。
- 目前只有 ONNX Runtime 有资产缓存；完全离线时需要另行预取其余依赖。

### 5.1 Git 镜像

CMake 的 git 依赖和 PX4 的源码获取都可使用 Git 的 `insteadOf`：

```bash
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="url.file:///path/to/git-mirror/.insteadOf"
export GIT_CONFIG_VALUE_0="https://github.com/"
```

- 镜像目录按 `<org>/<repo>.git` 布局，可用 `git clone --mirror` 生成，例如 `PX4/PX4-Autopilot.git`、`nanomsg/nng.git`。
- 变量可写入 `ops/local.env`；对 CMake 拉取的仓库与手工 `git clone` 都生效。
- `nlohmann-json` 是 HTTPS 单头下载，不经过 git，`insteadOf` 不覆盖；若 `raw.githubusercontent.com` 不可达，需要代理或单独的下载缓存。
- `scripts/install-ros2-jazzy.sh` 还依赖 `packages.ros.org` 与 `raw.githubusercontent.com` 上的 ROS key；受限网络需要 apt 源与 HTTP 代理配置。
- apt 与 pip 可分别指向系统 / PyPI 的内部镜像；例如 pip 可设置 `PIP_INDEX_URL`。

## 6. 构建 SimLibs 与 Blocks

```bash
source ops/local.env
scripts/fetch-deps.sh
./build.sh simlibs_release
./build.sh package_blocks_development
```

- 首次构建（含依赖下载）时间较长，通常在 1.5–2.5 小时；中断后可重跑。
- 切换 `UE_ROOT` 或构建目录变更后，先执行 `./build.sh clean` 再重新构建。
- 构建产物包括 `build/`、`_deps/`、`packages/`、`unreal/Blocks/Saved/`；这些不提交到 Git。

## 7. 运行与验证

```bash
source ops/local.env
scripts/host-check.sh
./packages/Blocks/Development/Linux/Blocks.sh -RenderOffScreen
```

- 另开终端安装 Python 客户端：

```bash
python3 -m venv /path/to/venv-pas
source /path/to/venv-pas/bin/activate
python -m pip install -U pip
python -m pip install -e client/python/projectairsim
```

- Blocks 已运行时可以跑冒烟测试：

```bash
PAS_OUT=/tmp/pas-smoke python scripts/smoke.py
```

- `host-check.sh` 的结果应无 FAIL；缺资产或工具链时会给出对应提示。

## 8. ROS 2 bridge

```bash
sudo scripts/install-ros2-jazzy.sh
source /opt/ros/jazzy/setup.bash
cd ros
colcon build --packages-select projectairsim_ros2_cpp \
  --cmake-args -DBUILD_TESTING=OFF -DCMAKE_CXX_FLAGS=-DMSGPACK_NO_BOOST
source install/setup.bash
cd ..
```

- 安装脚本会安装 ROS 2 Jazzy、MAVROS 与 GeographicLib 数据集；需要 root 与网络（见 §5）。
- 构建前先确认 `source ops/local.env` 与系统 ROS 环境。

## 9. PX4 SITL 1.16.1

资产目录中的 `PX4-Autopilot-v1.16.1-src.tar.zst` 是源码快照，**不含 `.git`**。PX4 顶层 `Makefile` 检测不到 `.git` 会中止，因此不能解压后直接 `make`。构建 PX4 时使用官方 Git 方式获取 v1.16.1：

```bash
git clone --recursive --branch v1.16.1 https://github.com/PX4/PX4-Autopilot.git
cd PX4-Autopilot
python3 -m venv /path/to/venv-px4
source /path/to/venv-px4/bin/activate
bash Tools/setup/ubuntu.sh --no-nuttx --no-sim-tools
make px4_sitl_default
```

- `Tools/setup/ubuntu.sh` 需要网络安装系统包与 Python 依赖；在虚拟环境内执行时 Python 依赖进入该环境。
- 单机 SITL 可用 `make px4_sitl none_iris` 启动；多机场景、端口和命名空间示例见 `ops/README.md` 与 `ops/scenes/`。
- 上游 Project AirSim 文档中的 PX4 版本示例为 1.12.3；本平台按 1.16.1 构建。
- 每次重启 Blocks / 模拟器后需要重启 PX4。

## 10. 已知问题

- 不要运行上游的 `setup_linux_dev_tools.sh`：它在 Ubuntu 24.04 上会添加不存在的 LLVM 13 apt 源并退出。按 §2.2 的列表安装依赖。
- 系统 `ninja` 可能低于 1.12；`host-check.sh` 会提示，按 §2.2 处理。
- `vulkaninfo --summary` 只有 llvmpipe 或没有 NVIDIA 设备时，检查驱动和 Vulkan ICD；`scripts/host-setup.sh --apply` 可补 ICD。
- 网络受限时按 §5 配置镜像或代理；先确保 `scripts/fetch-deps.sh` 命中 ONNX Runtime 缓存，再重新构建。
- 资产解包或下载后文件权限不可读时，运行 `scripts/host-check.sh --fix-perms`。
- 修改 `UE_ROOT` 后清理构建目录再重跑；不要在多个 UE 根目录间复用同一构建树。

## 11. 许可

- 上游 Project AirSim 以 MIT 发布，保留上游 `LICENSE`。
- UE 引擎与 Epic 资产按 Epic EULA 管理；使用、复制或再分发前确认授权范围。
- 资产目录中的第三方资产和模型权重许可见该目录的 `README.md`；其中 Factory_ue5 / DriveableMarsRover 资产的来源与再分发权限已确认（2026-12-28）。
