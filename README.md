# XGC ROS1 Utilities

C++ headers for parameter access, namespaces, scheduling and topic statistics.
Use the `ros1_utils` catkin component and include headers from `ros1_utils/`.

The scheduling headers use the state machine worker SDK. No ROS service is
started by installing these headers. Use the package for your ROS distribution.

```sh
sudo apt install "ros-${ROS_DISTRO}-xgc-ros1-utils"
rospack find ros1_utils
```

Supported combinations are Melodic on Ubuntu 18.04 and Noetic on Ubuntu 20.04.
See [LICENSE](LICENSE) for the MIT terms.
