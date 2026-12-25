#!/usr/bin/env bash
# release-plan.sh: prints the tag release.yaml should publish, or nothing.
# A release packages the newest server release at HEAD: v<server
# version>-<build number>. There is nothing to publish when that tag exists,
# or when the newest release of the same server version already ships what
# HEAD would. HEAD must have passed ci, which release.yaml runs on main.
set -euo pipefail
cd "$(dirname "$0")/.."

# What ships in a package; a change elsewhere (README, CI) makes no release.
SHIPPED=(spk licenses LICENSE scripts/build-spk.sh scripts/bundle.sh)

server="${SERVER_VERSION:-$(scripts/server-version.sh)}"
tag="v$server-$(scripts/build-number.sh)"
git fetch --quiet --tags origin

if git rev-parse --quiet --verify "refs/tags/$tag" >/dev/null; then
    echo "$tag is released" >&2
    exit 0
fi
newest="$(git tag --list "v$server-*" | sort -V | tail -n 1)"
if [ -n "$newest" ] && git diff --quiet "$newest" HEAD -- "${SHIPPED[@]}"; then
    echo "$newest already ships server $server and HEAD's package" >&2
    exit 0
fi

sha="$(git rev-parse HEAD)"
conclusion="$(gh run list --workflow ci.yaml --branch main --commit "$sha" --limit 1 \
    --json conclusion --jq '.[0].conclusion // "none"')"
if [ "$conclusion" != success ]; then
    echo "ci for ${sha:0:8} concluded '$conclusion'; $tag waits for a green run" >&2
    exit 0
fi
echo "$tag"
