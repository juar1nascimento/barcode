#!/usr/bin/env bash
set -Eeuo pipefail
cd "$(dirname "$0")"
if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run on Debian 13 amd64 with sudo ./build.sh" >&2
  exit 1
fi
command -v lb >/dev/null || { echo "live-build is not installed" >&2; exit 2; }
[[ "$(dpkg --print-architecture)" == "amd64" ]] || { echo "amd64 host required" >&2; exit 3; }
lb config
lb build
find . -maxdepth 1 -type f -name '*.iso' -printf '%f %s bytes\n'
echo "Build only: no USB or physical disk is written."
