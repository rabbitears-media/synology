#!/usr/bin/env bash
# build-number.sh: the package's build number, the part of its DSM version
# after the server version: the commit count of HEAD, which only grows.
set -euo pipefail
[ "$(git rev-parse --is-shallow-repository)" = false ] ||
    { echo "error: a shallow clone cannot count commits; fetch the full history" >&2; exit 1; }
git rev-list --count HEAD
