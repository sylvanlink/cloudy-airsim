#!/usr/bin/env bash
# 安装 ROS 2 Jazzy + MAVROS（Ubuntu 24.04）。需要 root；幂等，可重复执行。
# 用法: sudo bash scripts/install-ros2-jazzy.sh
set -euo pipefail

if [[ ${EUID} -ne 0 ]]; then
    echo "需要 root：sudo bash $0" >&2
    exit 1
fi

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y software-properties-common curl
add-apt-repository -y universe

KEYRING=/usr/share/keyrings/ros-archive-keyring.gpg
if [[ ! -f "$KEYRING" ]]; then
    curl -sSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.key -o "$KEYRING"
fi

CODENAME="$(. /etc/os-release && echo "$UBUNTU_CODENAME")"
echo "deb [arch=$(dpkg --print-architecture) signed-by=$KEYRING] http://packages.ros.org/ros2/ubuntu $CODENAME main" \
    > /etc/apt/sources.list.d/ros2.list

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    ros-jazzy-ros-base \
    ros-jazzy-rosidl-default-generators \
    ros-jazzy-ament-cmake-gtest \
    ros-jazzy-tf2-ros \
    ros-jazzy-geometry-msgs \
    ros-jazzy-nav-msgs \
    ros-jazzy-sensor-msgs \
    ros-jazzy-rosgraph-msgs \
    ros-jazzy-std-msgs \
    ros-jazzy-mavros \
    ros-jazzy-mavros-extras \
    geographiclib-tools \
    ros-dev-tools

# MAVROS GPS 插件需要 GeographicLib 数据集（egm96-5 等）
if [ -x /opt/ros/jazzy/lib/mavros/install_geographiclib_datasets.sh ]; then
  /opt/ros/jazzy/lib/mavros/install_geographiclib_datasets.sh
fi

echo
echo "完成。下一步："
echo "  source /opt/ros/jazzy/setup.bash"
echo "  cd ros && colcon build --packages-select projectairsim_ros2_cpp"
