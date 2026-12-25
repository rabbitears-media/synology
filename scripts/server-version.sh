#!/usr/bin/env bash
# server-version.sh: the version of the newest server release, without its v.
set -euo pipefail
tag="$(curl --fail --silent --show-error --location --max-time 60 \
    ${GH_TOKEN:+--header "Authorization: Bearer $GH_TOKEN"} \
    https://api.github.com/repos/rabbitears-media/server/releases/latest | jq -r .tag_name)"
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "error: newest server release tag is '$tag'" >&2; exit 1; }
echo "${tag#v}"
