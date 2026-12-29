#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

INSTALL_ROOT=""
OUTPUT_DIR=""
ROS_DISTRO="${ROS_DISTRO:-noetic}"

metadata="$REPO_ROOT/.xgc2/product.yml"
if [[ -f "$REPO_ROOT/.xgc2/release.yml" ]]; then
  [[ ! -e "$metadata" ]] || { echo "ambiguous descriptor" >&2; exit 1; }
  metadata="$REPO_ROOT/.xgc2/release.yml"
fi
VERSION="$(awk '/^version:/ {print $2; exit}' "$metadata")"
case "$ROS_DISTRO" in
  melodic) suite=bionic ;;
  noetic) suite=focal ;;
  *) echo "unsupported ROS release" >&2; exit 1 ;;
esac
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ && "${PACKAGE_VERSION:-$VERSION}" == "$VERSION" ]] || {
  echo "package version disagrees with the product descriptor" >&2
  exit 1
}
grep -Fxq "    $suite: $VERSION" "$metadata"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$REPO_ROOT" show -s --format=%ct HEAD)}"
[[ "$SOURCE_DATE_EPOCH" =~ ^[0-9]+$ ]]

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-root)
      INSTALL_ROOT="$2"
      shift 2
      ;;
    --output-dir)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "${INSTALL_ROOT}" || -z "${OUTPUT_DIR}" ]]; then
  echo "--install-root and --output-dir are required" >&2
  exit 1
fi

ARCH="$(dpkg --print-architecture)"
PACKAGE="ros-${ROS_DISTRO}-xgc-ros1-utils"
PREFIX="/opt/ros/${ROS_DISTRO}"
PREFIX_ROOT="${INSTALL_ROOT}${PREFIX}"
BUILD_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "${BUILD_DIR}"
}
trap cleanup EXIT

mkdir -p "${OUTPUT_DIR}"
if compgen -G "$OUTPUT_DIR/*.deb" >/dev/null; then
  echo "refusing to replace or mix existing package output" >&2
  exit 1
fi

pkg_root="${BUILD_DIR}/${PACKAGE}"
mkdir -p "${pkg_root}/DEBIAN" "${pkg_root}/usr/share/doc/${PACKAGE}"

copy_path() {
  local src="$1"
  if [[ -e "${src}" ]]; then
    mkdir -p "${pkg_root}$(dirname "${src#${INSTALL_ROOT}}")"
    cp -a "${src}" "${pkg_root}${src#${INSTALL_ROOT}}"
  fi
}

copy_path "${PREFIX_ROOT}/share/ros1_utils"
copy_path "${PREFIX_ROOT}/include/ros1_utils"
grep -Fq "<version>${VERSION%-*}</version>" "${pkg_root}${PREFIX}/share/ros1_utils/package.xml"

if [[ ! -d "${pkg_root}${PREFIX}/share/ros1_utils" ]]; then
  echo "missing installed ros1_utils share directory" >&2
  exit 1
fi

cat > "${pkg_root}/DEBIAN/control" <<EOF
Package: ${PACKAGE}
Version: ${VERSION}
Section: misc
Priority: optional
Architecture: ${ARCH}
Conflicts: ros-${ROS_DISTRO}-xgc2-ros1-utils
Replaces: ros-${ROS_DISTRO}-xgc2-ros1-utils
Maintainer: XGroundControl Maintainers <apt@xgroundcontrol.com>
Depends: libeigen3-dev, ros-${ROS_DISTRO}-roscpp, ros-${ROS_DISTRO}-rosgraph-msgs, libxgc-state-machine-dev (>= 0.2.0-7~)
Description: XGC ROS1 utility headers
 Header package for ROS1-coupled parameter, namespace, and topic
 quality helpers.
EOF

printf '%s package\n' "${PACKAGE}" > "${pkg_root}/usr/share/doc/${PACKAGE}/README"

LICENSE_FILE="${REPO_ROOT}/LICENSE"
if [[ ! -f "${LICENSE_FILE}" || ! -s "${LICENSE_FILE}" || -L "${LICENSE_FILE}" ]]; then
  echo "missing, empty, or symlinked MIT LICENSE file: ${LICENSE_FILE}" >&2
  exit 1
fi
if LC_ALL=C grep -q $'\r' "${LICENSE_FILE}"; then
  echo "carriage return (CR) found in LICENSE file: ${LICENSE_FILE}" >&2
  exit 1
fi
if grep -Eiq '(^|[^A-Za-z0-9_])(PENDING|TODO|FIXME)([^A-Za-z0-9_]|$)|MISSING LICENSE|DO NOT PUBLISH|VERIFY BEFORE' "${LICENSE_FILE}"; then
  echo "forbidden placeholder token found in LICENSE file: ${LICENSE_FILE}" >&2
  exit 1
fi
if grep -Fq "LicenseRef-XGC-NonCommercial" "${LICENSE_FILE}"; then
  echo "refusing to overwrite MIT package ros1_utils with NonCommercial license: ${LICENSE_FILE}" >&2
  exit 1
fi
if ! grep -Fq "MIT License" "${LICENSE_FILE}" ||    ! grep -Fq "Copyright (c) 2026 XGC Team" "${LICENSE_FILE}" ||    ! grep -Fq "Permission is hereby granted, free of charge" "${LICENSE_FILE}"; then
  echo "invalid MIT license content in ${LICENSE_FILE}" >&2
  exit 1
fi
copyright_file="${pkg_root}/usr/share/doc/${PACKAGE}/copyright"
{
  printf 'Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/\n'
  printf 'Upstream-Name: ros1_utils\n'
  printf 'Upstream-Contact: XGC Team <apt@xgroundcontrol.com>\n'
  printf 'Source: https://github.com/XGroundControl/xgc-ros1-utils\n\n'
  printf 'Files: *\n'
  printf 'Copyright: 2026 XGC Team\n'
  printf 'License: MIT\n'
  printf 'Comment: Header-only ROS1 utility package. External APT dependencies\n'
  printf ' (libeigen3-dev, ros-%s-roscpp, ros-%s-rosgraph-msgs,\n' "${ROS_DISTRO}" "${ROS_DISTRO}"
  printf ' libxgc-state-machine-dev) are not bundled and remain under their own licenses.\n'
  tr -d '\r' < "${LICENSE_FILE}" | awk '{ if ($0 == "") print " ."; else print " " $0 }'
} > "${copyright_file}"
"${SCRIPT_DIR}/check_copyright_file.sh" "${copyright_file}"
find "${pkg_root}" -type d -exec chmod 0755 {} +
find "${pkg_root}" -type f -exec chmod 0644 {} +
chmod 0755 "${pkg_root}/DEBIAN"
find "$pkg_root" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
deb="$OUTPUT_DIR/${PACKAGE}_${VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "$pkg_root" "$BUILD_DIR/output.deb" >/dev/null
cp --no-clobber "$BUILD_DIR/output.deb" "$deb"
cmp -s "$BUILD_DIR/output.deb" "$deb" || { echo "output changed during packaging" >&2; exit 1; }
find "${OUTPUT_DIR}" -maxdepth 1 -type f -name "${PACKAGE}_*.deb" -print | sort
