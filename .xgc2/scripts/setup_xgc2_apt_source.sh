#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${XGC2_APT_DISTRIBUTION:-}" ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  XGC2_APT_DISTRIBUTION="${VERSION_CODENAME:?OS suite is required}"
fi
distribution="${XGC2_APT_DISTRIBUTION}"
component="${XGC2_APT_COMPONENT:-main}"
list_file="${XGC2_APT_LIST_FILE:-/etc/apt/sources.list.d/xgc2.list}"
case "${distribution}" in
  bionic|focal) ;;
  *) echo "ROS1 utils supports Bionic or Focal, got ${distribution}" >&2; exit 1 ;;
esac

dpkg -s ca-certificates >/dev/null
bash "$(dirname "$0")/product-apt.sh" "$distribution" "$component"
apt-get update -o Dir::Etc::sourcelist="${list_file}" -o Dir::Etc::sourceparts="-" -o APT::Get::List-Cleanup="0"
