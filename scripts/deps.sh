#!/usr/bin/env bash
# deps.sh: fails naming each tool the build and tests need that is missing.
set -euo pipefail
missing=()
for t in curl jq git gzip md5sum sha256sum file python3 shellcheck; do
    command -v "$t" >/dev/null || missing+=("$t")
done
grep -q 'GNU tar' <<< "$(tar --version 2>/dev/null; gtar --version 2>/dev/null)" || missing+=("GNU tar (gtar)")
[ "${#missing[@]}" -eq 0 ] || { echo "missing: ${missing[*]}" >&2; exit 1; }
command -v docker >/dev/null || echo "note: make test-dsm needs docker" >&2
command -v timeout >/dev/null || echo "note: make test-dsm needs timeout (coreutils)" >&2
command -v busybox >/dev/null || echo "note: without busybox, make test-spk skips the BusyBox sh parse" >&2
