#!/usr/bin/env bash
set -euo pipefail
feed="$(cd "$(dirname "$0")" && pwd)/feed.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

# spk <version> <arch>: a stand-in package with an INFO and some payload.
spk() {
    mkdir -p "$tmp/src-$2"
    printf 'package="rabbit-ears"\nversion="%s"\ndisplayname="Rabbit Ears"\ndescription="A media server."\nmaintainer="M"\nmaintainer_url="https://m"\ndistributor="D"\ndistributor_url="https://d"\n' \
        "$1" > "$tmp/src-$2/INFO"
    head -c "$((1000 + ${#2}))" /dev/zero > "$tmp/src-$2/package.tgz"
    tar -C "$tmp/src-$2" -cf "$tmp/dist/rabbit-ears-$1-$2.spk" INFO package.tgz
}

mkdir -p "$tmp/dist"
spk 0.59.1-7 x86_64
spk 0.59.1-7 armv8
GITHUB_REPOSITORY=example/synology "$feed" v0.59.1-7 "$tmp/dist" "$tmp/site" >/dev/null

for arch in x86_64 armv8; do
    f="$tmp/site/$arch/index.json"
    file="$tmp/dist/rabbit-ears-0.59.1-7-$arch.spk"
    [ "$(jq '.packages | length' "$f")" = 1 ] || fail "$arch: not one package"
    p="$(jq -c '.packages[0]' "$f")"
    [ "$(jq -r .version <<< "$p")" = 0.59.1-7 ] || fail "$arch: version $(jq -r .version <<< "$p")"
    [ "$(jq -r .link <<< "$p")" = "https://github.com/example/synology/releases/download/v0.59.1-7/rabbit-ears-0.59.1-7-$arch.spk" ] ||
        fail "$arch: link $(jq -r .link <<< "$p")"
    [ "$(jq -r .md5 <<< "$p")" = "$(md5sum "$file" | cut -d' ' -f1)" ] || fail "$arch: md5 is not the package's"
    [ "$(jq -r .size <<< "$p")" = "$(wc -c < "$file" | tr -d ' ')" ] || fail "$arch: size is not the package's"
    [ "$(jq -r .qinst <<< "$p")" = false ] || fail "$arch: qinst would skip the install wizard"
    [ "$(jq -r .dname <<< "$p")" = "Rabbit Ears" ] || fail "$arch: dname $(jq -r .dname <<< "$p")"
    [ "$(jq -r '.thumbnail[0]' <<< "$p")" = https://example.github.io/synology/icon-256.png ] || fail "$arch: thumbnail"
    grep -qF "https://example.github.io/synology/$arch/index.json" "$tmp/site/index.html" || fail "index.html lacks the $arch source"
done
[ -s "$tmp/site/icon-256.png" ] || fail "no icon"

if GITHUB_REPOSITORY=example/synology "$feed" v0.59.1-8 "$tmp/dist" "$tmp/site2" >/dev/null 2>&1; then
    fail "a package of another version was listed under v0.59.1-8"
fi
echo ok
