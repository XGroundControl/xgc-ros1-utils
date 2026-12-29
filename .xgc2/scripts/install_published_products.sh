#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEBIAN_FRONTEND=noninteractive
"${SCRIPT_DIR}/setup_xgc2_apt_source.sh"
list_file="${XGC2_APT_LIST_FILE:-/etc/apt/sources.list.d/xgc2.list}"
apt-get -o Dir::Etc::sourcelist="$list_file" -o Dir::Etc::sourceparts=- install \
  -y --no-remove --no-install-recommends libxgc-state-machine-dev
installed="$(dpkg-query -W -f='${Version}' libxgc-state-machine-dev)"
echo "Build dependency: libxgc-state-machine-dev ${installed} (minimum 0.2.0-7~)"
dpkg --compare-versions "${installed}" ge '0.2.0-7~' || {
  echo "ROS1 utils requires published SDK >= 0.2.0-7~; installed ${installed}" >&2
  exit 1
}
