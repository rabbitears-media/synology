#!/usr/bin/env bash
# test-dsm.sh <spk>: runs test/dsm-sim.sh on the package in a BusyBox
# container of the package's CPU family (under emulation when the host's
# differs). DSM_SIM_IMAGE names another image with a BusyBox userland.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
spk="$(cd "$(dirname "${1:?usage: test-dsm.sh <spk>}")" && pwd)/$(basename "$1")"

case "$spk" in
    *-x86_64.spk) platform=linux/amd64 ;;
    *-armv8.spk) platform=linux/arm64 ;;
    *) echo "error: $spk names no arch this script knows" >&2; exit 1 ;;
esac
# --init reaps an exited server, as DSM's init does.
timeout 600 docker run --rm --init --platform "$platform" --entrypoint /bin/sh \
    --volume "$spk:/pkg.spk:ro" --volume "$root/test/dsm-sim.sh:/dsm-sim.sh:ro" \
    "${DSM_SIM_IMAGE:-busybox:1.37}" /dsm-sim.sh /pkg.spk
