#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <copyright_path>" >&2
  exit 2
fi

copyright_path="$1"

if [[ ! -f "${copyright_path}" || ! -s "${copyright_path}" || -L "${copyright_path}" ]]; then
  echo "missing, empty, or symlinked copyright file: ${copyright_path}" >&2
  exit 1
fi

if LC_ALL=C grep -q $'\r' "${copyright_path}"; then
  echo "carriage return (CR) found in copyright file: ${copyright_path}" >&2
  exit 1
fi

if ! grep -Fxq "Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/" "${copyright_path}"; then
  echo "missing DEP-5 Format header in copyright file: ${copyright_path}" >&2
  exit 1
fi

if grep -Eiq '(^|[^A-Za-z0-9_])(PENDING|TODO|FIXME)([^A-Za-z0-9_]|$)|MISSING LICENSE|DO NOT PUBLISH|VERIFY BEFORE' "${copyright_path}"; then
  echo "forbidden placeholder token found in copyright file: ${copyright_path}" >&2
  exit 1
fi

if grep -Fq "LicenseRef-XGC-NonCommercial" "${copyright_path}"; then
  echo "refusing NonCommercial license text in MIT-licensed ros1_utils copyright: ${copyright_path}" >&2
  exit 1
fi

for required in \
  "Upstream-Name: ros1_utils" \
  "License: MIT" \
  "Copyright: 2026 XGC Team" \
  "Permission is hereby granted, free of charge"
do
  if ! grep -Fq "${required}" "${copyright_path}"; then
    echo "copyright file missing required text '${required}': ${copyright_path}" >&2
    exit 1
  fi
done
