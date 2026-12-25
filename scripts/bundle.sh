#!/usr/bin/env bash
# bundle.sh <arch> <cache dir> <package dir>: puts the pinned static tools
# the server runs into <package dir>/bin, with their license notices in
# <package dir>/licenses:
# - ffmpeg and ffprobe from mwader/static-ffmpeg, the build the server's CI
#   tests against. DSM's own ffmpeg is too old and lacks libx264 and
#   libx265.
# - pkill and nice from BusyBox. The server needs both at start, and DSM's
#   base system has no pkill.
# Each comes from the one layer of a Docker Hub image for arch, fetched by
# its digest, which is its SHA-256. Static musl binaries run on every DSM 7
# kernel.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"

# Raising a pin: the image tag and each arch's layer digest (README
# "Bundled tools"); for ffmpeg also the wader/static-ffmpeg commit the tag
# was built from.
FFMPEG_TAG=9.1-1
FFMPEG_RECIPE=6ae2dd4fd0a3565de18a07ac7f0e3d53598dacb4
BUSYBOX_TAG=1.37.0-musl

usage="usage: bundle.sh <arch> <cache dir> <package dir>"
arch="${1:?$usage}"
cache="${2:?$usage}"
pkg="${3:?$usage}"
case "$arch" in
    x86_64)
        ffmpeg_layer=9c0dcdf3403b0b4f03b58463c96b1d58f97180a75fc6dd29637b6c06e30d2fbf
        busybox_layer=c5d667da52f4bd7995a1024b423218afbb209f6cc465000d5141ced100827f4a
        ;;
    armv8)
        ffmpeg_layer=3a8b082ffb5f8e61937bda49bafe625c8a7221a4afb5d0fc2b6c9dd8578506a1
        busybox_layer=61debed77f7e72fe616a3e1979fb25c09fd55c1ef465ff2e3dfb0d7a9d52e96b
        ;;
    *) echo "error: no tools are pinned for $arch" >&2; exit 1 ;;
esac

tar=tar
command -v gtar >/dev/null && tar=gtar

# layer <image> <digest>: prints the cached path of the image layer with
# digest once its checksum matches.
layer() {
    local file="$cache/layer-$2.tar.gz" token
    if [ ! -f "$file" ]; then
        token="$(curl --fail --silent --show-error --max-time 60 \
            "https://auth.docker.io/token?service=registry.docker.io&scope=repository:$1:pull" | jq -r .token)"
        curl --fail --silent --show-error --location --retry 3 --max-time 900 \
            --header "Authorization: Bearer $token" --output "$file.part" \
            "https://registry-1.docker.io/v2/$1/blobs/sha256:$2"
        mv "$file.part" "$file"
    fi
    echo "$2  $file" | sha256sum --check --quiet - >&2 || { rm -f "$file"; echo "error: $file is not layer $2" >&2; exit 1; }
    echo "$file"
}

mkdir -p "$pkg/bin" "$pkg/licenses"

ffmpeg="$(layer mwader/static-ffmpeg "$ffmpeg_layer")"
"$tar" -xzf "$ffmpeg" -C "$pkg/bin" ffmpeg ffprobe
"$tar" -xzOf "$ffmpeg" versions.json > "$pkg/licenses/ffmpeg-versions.json"
version="$(jq -r .ffmpeg "$pkg/licenses/ffmpeg-versions.json")"
{
    sed -e "s/@VERSION@/$version/" -e "s/@TAG@/$FFMPEG_TAG/" -e "s/@RECIPE@/$FFMPEG_RECIPE/g" \
        "$root/licenses/ffmpeg-notice.txt"
    echo
    cat "$root/licenses/GPL-3.0.txt"
} > "$pkg/licenses/ffmpeg.txt"

# The image's applets are hard links to bin/[.
busybox="$(layer library/busybox "$busybox_layer")"
"$tar" -xzOf "$busybox" 'bin/[' > "$pkg/bin/busybox"
chmod 0755 "$pkg/bin/busybox"
ln -sf busybox "$pkg/bin/pkill"
ln -sf busybox "$pkg/bin/nice"
{
    sed -e "s/@VERSION@/${BUSYBOX_TAG%-musl}/g" -e "s/@TAG@/$BUSYBOX_TAG/" "$root/licenses/busybox-notice.txt"
    echo
    cat "$root/licenses/GPL-2.0.txt"
} > "$pkg/licenses/busybox.txt"
