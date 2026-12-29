#!/usr/bin/env bash
set -euo pipefail

ROS_DISTRO="${ROS_DISTRO:-noetic}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="/opt/ros/${ROS_DISTRO}"

dpkg -s "ros-${ROS_DISTRO}-xgc-ros1-utils" >/dev/null
rospack find ros1_utils >/dev/null
test -f "${PREFIX}/include/ros1_utils/namespace_utils.h"
test -f "${PREFIX}/include/ros1_utils/param_utils.h"
test -f "${PREFIX}/include/ros1_utils/time_utils.h"
test -f "${PREFIX}/include/ros1_utils/topic_stats.h"
test -f "${PREFIX}/include/ros1_utils/queued_owner.h"
test -f "${PREFIX}/include/ros1_utils/adaptive_owner_loop.h"
test ! -e "${PREFIX}/include/ros1_utils/loop_controller.h"
test ! -e "${PREFIX}/include/ros1_utils/vrpn_topics.h"
test ! -e "${PREFIX}/include/controller_runtime/time/loop_controller.h"
test ! -e "${PREFIX}/include/control_utils/ugv_identification.h"
test ! -e "${PREFIX}/lib/libros1_utils_ugv_identification.so"
cmake_extra="${PREFIX}/share/ros1_utils/cmake/ros1_utils-state-machine.cmake"
test -f "${cmake_extra}"
grep -Fq 'find_package(xgc_state_machine 0.2.0 REQUIRED CONFIG COMPONENTS workers)' "${cmake_extra}"
grep -Fq '${XGC_STATE_MACHINE_INCLUDE_DIRS}' "${cmake_extra}"
grep -Fq 'xgc_state_machine::workers' "${cmake_extra}"
if grep -Eiq 'xgc2_state_machine' "${PREFIX}/share/ros1_utils/cmake/"*.cmake; then
  echo "retired xgc2_state_machine reference remains in installed ros1_utils CMake files" >&2
  exit 1
fi

downstream_ws="$(mktemp -d)"
cleanup() {
  rm -rf "${downstream_ws}"
}
trap cleanup EXIT

mkdir -p "${downstream_ws}/src/ros1_utils_downstream_smoke/src"
cat > "${downstream_ws}/src/ros1_utils_downstream_smoke/package.xml" <<'EOF'
<?xml version="1.0"?>
<package format="2">
  <name>ros1_utils_downstream_smoke</name>
  <version>0.0.0</version>
  <description>Downstream compile smoke test for ros1_utils deb exports.</description>
  <maintainer email="apt@xgroundcontrol.com">XGroundControl Maintainers</maintainer>
  <license>MIT</license>
  <buildtool_depend>catkin</buildtool_depend>
  <depend>roscpp</depend>
  <depend>ros1_utils</depend>
</package>
EOF

cat > "${downstream_ws}/src/ros1_utils_downstream_smoke/CMakeLists.txt" <<'EOF'
cmake_minimum_required(VERSION 3.0.2)
project(ros1_utils_downstream_smoke)

find_package(catkin REQUIRED COMPONENTS
  ros1_utils
)

if(NOT TARGET xgc_state_machine::workers)
  message(FATAL_ERROR "ros1_utils must export xgc_state_machine::workers")
endif()
if(xgc2_state_machine_FOUND)
  message(FATAL_ERROR "ros1_utils must not resolve retired xgc2_state_machine")
endif()
if(TARGET xgc2_state_machine::workers)
  message(FATAL_ERROR "ros1_utils must not expose retired target xgc2_state_machine::workers")
endif()
list(FIND ros1_utils_LIBRARIES "xgc_state_machine::workers" _ros1_utils_sm_idx)
if(_ros1_utils_sm_idx EQUAL -1)
  message(FATAL_ERROR "ros1_utils_LIBRARIES missing xgc_state_machine::workers")
endif()
list(FIND ros1_utils_LIBRARIES "xgc2_state_machine::workers" _ros1_utils_legacy_idx)
if(NOT _ros1_utils_legacy_idx EQUAL -1)
  message(FATAL_ERROR "ros1_utils_LIBRARIES still references retired xgc2_state_machine::workers")
endif()
find_package(xgc2_state_machine QUIET CONFIG)
if(xgc2_state_machine_FOUND)
  message(FATAL_ERROR "retired xgc2_state_machine CMake package must not be discoverable")
endif()

catkin_package()

add_executable(${PROJECT_NAME}
  src/main.cpp
)
target_compile_features(${PROJECT_NAME} PUBLIC cxx_std_17)
target_include_directories(${PROJECT_NAME} PRIVATE
  ${catkin_INCLUDE_DIRS}
)
target_link_libraries(${PROJECT_NAME}
  ${catkin_LIBRARIES}
)
EOF

cat > "${downstream_ws}/src/ros1_utils_downstream_smoke/src/main.cpp" <<'EOF'
#include <deque>

#include <ros/ros.h>

#include "ros1_utils/namespace_utils.h"
#include "ros1_utils/param_utils.h"
#include "ros1_utils/time_utils.h"
#include "ros1_utils/topic_stats.h"
#include "ros1_utils/queued_owner.h"
#include "ros1_utils/adaptive_owner_loop.h"

// Compile/link the public timer path without requiring a ROS master for this smoke.
void timerSurface(ros::NodeHandle& nh) {
    ros1_utils::DomainDeadline<int> timer(nh, [] {});
    timer.arm(1, [] { return ros::Duration(1); });
    timer.cancel();
}

int main(int argc, char** argv) {
    ros::init(argc, argv, "ros1_utils_downstream_smoke", ros::init_options::AnonymousName);
    ros::CallbackQueue queue;
    unsigned turns = 0;
    ros1_utils::QueuedOwnerTurn turn(queue, [&] { ++turns; });
    turn.request();
    turn.request();
    queue.callOne(ros::WallDuration(0));
    turn.beginTurn();
    turn.cancel();
    if (turns != 1) return 5;
    ros1_utils::AdaptiveOwnerLoop loop;

    if (ros1_utils::nameFromNamespacePrefix("/swarm/uav12/controller", "/uav") !=
        "uav12") {
        return 1;
    }

    ros1_utils::PositionQualityConfig quality_config;
    quality_config.window_size = 3;
    ros1_utils::PositionQualityDetector detector(quality_config);
    detector.process(1.0, 2.0, 3.0);
    const auto repeated = detector.process(1.0, 2.0, 3.0);
    if (repeated.frame_is_valid) {
        return 2;
    }

    const std::deque<double> dt_window{0.1, 0.2, 0.3};
    if (ros1_utils::TopicStatsManager::calculateJitter(dt_window) <= 0.0) {
        return 3;
    }
    if (ros1_utils::samplePeriodSec(true, 1.0, 1.25) != 0.25) {
        return 4;
    }

    return 0;
}
EOF

source "${PREFIX}/setup.bash"
cd "${downstream_ws}"
catkin_make \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_CXX_FLAGS_RELEASE="-O3 -DNDEBUG" \
  -DCMAKE_C_FLAGS_RELEASE="-O3 -DNDEBUG"
source devel/setup.bash
./devel/lib/ros1_utils_downstream_smoke/ros1_utils_downstream_smoke

"${SCRIPT_DIR}/check_copyright_file.sh" "/usr/share/doc/ros-${ROS_DISTRO}-xgc-ros1-utils/copyright"
echo "Installed package check passed"
