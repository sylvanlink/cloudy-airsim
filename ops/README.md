# 环境档案

> id: cloudy-airsim-env
> status: draft
> owner: AirSim 平台
> scope: AirSim 构建 / 运行环境的分层、GPU profile 与换机步骤
> updated: 2026-12-28
> summary: 仓内只放环境文本（脚本 + GPU profile）；UE、资产、依赖缓存放外部目录；机器路径放本地 local.env。
> related: [从零构建指南](../BUILD.md)

## 三层划分

| 层 | 放什么 | 在哪 | 进 Git |
| --- | --- | --- | --- |
| 仓内文本 | 主机脚本、GPU profile、依赖锁 | `scripts/`、`ops/profiles/`、`deps.lock.tsv` | 是 |
| 外部资产 | UE 5.7.4、资产包、ONNX 等依赖缓存 | 文件存储 / 资产目录（建议按机器无关命名） | 否 |
| 机器本地 | `UE_ROOT`、缓存挂载点、Vulkan ICD 路径、构建产物 | `ops/local.env`、运行机器 | 否（`local.env` 已 ignore） |

原则：**profile 按 GPU / 驱动维护，路径按机器维护**。同一张卡可能装在多台机器上，路径不能写进 profile。

## 换机步骤

完整的主机依赖、PX4 与网络镜像步骤见 [从零构建指南](../BUILD.md)。

```bash
# 0. 复制本地配置并改路径
cp ops/local.env.example ops/local.env
$EDITOR ops/local.env

# 1. 主机准备（需要 root；先 dry-run 看要装什么；完整 apt 列表见 BUILD.md）
scripts/host-setup.sh
sudo scripts/host-setup.sh --apply

# 1b. ROS 2 Jazzy + MAVROS（需要 root；含 GeographicLib 数据集）
sudo scripts/install-ros2-jazzy.sh

# 2. 自检（不需要 root）
scripts/host-check.sh

# 3. 装资产 / 取依赖缓存（UE 与 cloudy-assets-airsim 先放好）
source ops/local.env
scripts/host-check.sh --fix-perms          # 从文件存储下载后 600/700 -> 750/640
scripts/use-assets.sh --bundle blocks-px4-four
scripts/fetch-deps.sh

# 旧整包方式（保留兼容，拆包场景不用）：
# scripts/install_assets.sh /path/to/airsim-assets-v1.1.0.tar.zst --sha256 <hex>

# 4. 构建
./build.sh simlibs_release
./build.sh package_blocks_development

# 4b. ROS 2 bridge（装了 ROS 2 Jazzy 后）
cd ros
source /opt/ros/jazzy/setup.bash
colcon build --packages-select projectairsim_ros2_cpp \
  --cmake-args -DBUILD_TESTING=OFF -DCMAKE_CXX_FLAGS=-DMSGPACK_NO_BOOST
source install/setup.bash
cd ..

# 5. 跑
./packages/Blocks/Development/Linux/Blocks.sh -RenderOffScreen
```

## 资产包（拆包）

资产根 `$CLOUDY_ASSETS_ROOT` 与资产目录同名（`cloudy-assets-airsim`），只放归档：

- 包：`environment/`、`shared/`、`nodes/`、`sensors/`，每个包带 `pack.json` + `SHA256SUMS`；
- 组合：`manifests/bundles/*.json`（`blocks-px4-four`、`blocks-rover-offroad`、`blocks-suv`、`blocks-all`）；
- 安装：`scripts/use-assets.sh --bundle <name>`（按 `requires` 闭包校验并解包）；
- 只校验：`scripts/use-assets.sh --bundle <name> --check`；
- 从文件存储下载后权限通常是 `600/700`，用 `scripts/host-check.sh --fix-perms` 修成 `750/640`；
- 旧整包入口 `scripts/install_assets.sh` 仍保留，但拆包场景用 `use-assets.sh`；
- 工厂环境：`scripts/use-assets.sh --bundle factory-quadrotor` 后运行 `scripts/run-factory.sh`
  （UE 编辑器 `-game`，地图 URL 用 `?game=/Script/ProjectAirSim.ProjectAirSimGameMode`
  覆盖旧 `AirSimGameMode`）；Factory 资产再分发许可已确认（2026-12-28）。
- MiniQuadCopter：`--bundle factory-miniquad`；场景 `ops/scenes/miniquad/scene_miniquad.jsonc`，
  robot config 为 `ops/scenes/miniquad/robot_quadrotor_miniquad.jsonc`（Chase 构图还可再调）。
- 火星车：`--bundle factory-mars-rover`；场景 `ops/scenes/mars-rover/scene_mars_rover.jsonc`，
  robot config 为 `ops/scenes/mars-rover/robot_rover_mars.jsonc`；车身是 `SK_DriveableMarsRover`
  静态化后的 `SM_DriveableMarsRover_Body`，材质用原 `skin01` 实例。
  车身静态网格已清除 UE 简单碰撞，但保留 Sim 碰撞；否则 Fast-Physics 的
  根 link 碰撞 sweep 会把视觉卡住（车只转轮不前进）。
- 预打包工厂：`Config/DefaultGame.ini` 已把 `demonstration` / `Assets` 加入 `MapsToCook`；
  `./build.sh package_blocks_development` 后可用
  `packages/Blocks/Development/Linux/Blocks.sh "/Game/Factory/Maps/demonstration?game=/Script/ProjectAirSim.ProjectAirSimGameMode"`。

两机 PX4 + MAVROS 示例场景在 `ops/scenes/px4-mavros-two/`：Drone1/Drone2 分别
`tcp-port=4560/4561`、`control-port=24540/24541`；MAVROS 用 `/uav1`、`/uav2` 命名空间，
`fcu_url` 分别为 `14540→14580`、`14541→14581`。

四机实验场景在 `ops/scenes/px4-mavros-four/`：`tcp-port=4560..4563`、`control-port=24540..24543`；
4 机可直接带 1 m 网格起飞（z 2.49–2.50 m，误差 ≤11 cm）。

## 复跑记录（2026-12-14）

在 Ubuntu 24.04（20 核 / 30 GB / RTX 5060 Ti 16 GB / 驱动 595.45.04）环境，用本仓
`19cce57` 复跑了链路：

| 项 | 结果 |
| --- | --- |
| host-check / 构建 / 单测 | 16 ok / 0 warn / 0 fail（含资产）；SimLibs 207/207；Blocks 1.8 GB（176.9 s）；单测 381/381 |
| 单机 Python 冒烟 | arm→takeoff→move→land；Chase 1280×720、下行 RGB 400×225、深度 float16 |
| 四机 PX4 Python 直控 | 4/4 arm/takeoff/land；1 m 网格误差 ≤0.17 m（派生场景把 `control-port` 改回 14540+i） |
| 四机 PX4 + MAVROS | 4/4 OFFBOARD+arm、AUTO.LAND；1 m 网格误差 ≤0.07 m，z 2.45 m（仓库原生 24540+i 场景） |
| ROS bridge 单机 | 11 个桥接话题 + `/clock`/`/tf`；clock 333.9 Hz、tf 451 Hz；Chase 1280×720 bgr8 约 17.5 Hz；arm/takeoff/land 均成功 |
| PX4 单机 + bridge | `scene_px4_sitl.jsonc`；arm/takeoff/land 成功，z 2.69→12.27→2.69 |
| 双机 group 服务 | `SceneTwoDrones` 31 话题；`arm_group`/`takeoff_group`/`land_group` 均成功，两机 z 4.22→2.69 |
| UGV ROS | `move_on_path`/`move_to_position` 均成功；`set_parameter` 返回 `unsupported for robot type: rover` |
| 混合场景并发 | Drone1+Rover1 两套服务；并发 `takeoff` 与 `move_to_position` 均成功 |
| 拆包资产 / 资产回读 | 12 包 604.25 MB；资产回读 33.31 GB 全 sha256 通过；`blocks-px4-four` 解包 sentinel 通过 |
| Factory 环境 | UE5.3 资产升级到 5.7；436/437 包 resaved（余下是 728 B 的 UE4.19 空包）；地图加载 1.02 s；无人机 smoke 取图通过 |
| 工厂预打包 | `package_blocks_development` 2m23s；`Blocks.sh` 加载 demonstration 并跑通 smoke |
| MiniQuadCopter | 旧 AirSim 模型 0.03 缩放、SimpleFlight 飞行；Chase 构图待调 |
| 火星车 | 骨骼车身静态化 11 材质槽、skin01 材质回填；工厂内前进约 56 m；节点包 384.61 MB |

已知行为：控制目标 `(2,-8,4.2)` 实测 `(2.36,-8.31,4.38)`，y/z 方向正确，x 有 0.3–0.6 m 的
SimpleFlight 到位偏差；UGV 路径终点误差约 3.6 m（SimpleDrive 的 3.16 m 容差 + 停车滑行），
服务本身 `success=True`。两机 MAVROS 未单独跑，四机 MAVROS 覆盖同一路径。

## GPU profile

| profile | GPU | 显存 | 驱动下限 | 状态 |
| --- | --- | --- | --- | --- |
| `5090d-v2` | RTX 5090 D v2 | 24 GB | 570 | 2026-12-13 实测通过 |
| `4090` | RTX 4090 | 24 GB | 535 | 未实测（模板） |
| `5060ti` | RTX 5060 Ti | 16 GB | 570 | 2026-12-14 复测通过 |

- 每个 profile 是一份 `.env`，`host-check.sh` 读它做驱动下限、显存、默认分辨率的检查；
- 新增机器：复制最接近的一份，改 `PAS_GPU_MATCH` / `PAS_DRIVER_MIN` / `PAS_UE_RES`，并在文件头写实测日期与结果；
- 显存只影响运行参数（分辨率、画质），不影响构建；构建只依赖 UE 工具链与 Ninja。

## 依赖缓存（可选，建议放文件存储）

完整网络依赖与镜像条件见 [从零构建指南](../BUILD.md)。`scripts/fetch-deps.sh` 优先用
`PAS_DEPS_CACHE`（默认 `~/airsim-deps-cache`）：

```bash
# 首次：下载并校验，存进缓存
PAS_DEPS_CACHE=/path/to/airsim-cache scripts/fetch-deps.sh
# 之后换机：从缓存播种，不再走 GitHub
PAS_DEPS_CACHE=/path/to/airsim-cache scripts/fetch-deps.sh
```

目前进缓存的是 ONNX Runtime（110 MB，GitHub 上最容易断的一个）。9 个 git 依赖由 CMake 克隆；
如果内网有镜像，可在构建前用 `insteadOf` 指过去（不动上游 CMake）：

```bash
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="url.file:///path/to/git-mirror/.insteadOf"
export GIT_CONFIG_VALUE_0="https://github.com/"
```

镜像目录按 `<org>/<repo>.git` 建（`git clone --mirror` 即可）。
