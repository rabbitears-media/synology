#!/usr/bin/env bash
# feed.sh <tag> <dist dir> <site dir>: writes the Package Center source for
# the release <tag> into <site dir>: <arch>/index.json for each package in
# <dist dir>, the very files attached to the release, plus the icon and the
# index.html people read. DSM fetches a source with a GET and does not
# filter it by arch, hence one source per arch.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"

tag="${1:?usage: feed.sh <tag> <dist dir> <site dir>}"
dist="${2:?usage: feed.sh <tag> <dist dir> <site dir>}"
site="${3:?usage: feed.sh <tag> <dist dir> <site dir>}"
repo="${GITHUB_REPOSITORY:-rabbitears-media/synology}"
base="https://${repo%%/*}.github.io/${repo#*/}"

die() { echo "error: $*" >&2; exit 1; }

mkdir -p "$site"
cp "$root/spk/PACKAGE_ICON_256.PNG" "$site/icon-256.png"
archs=()
for spk in "$dist"/*.spk; do
    [ -e "$spk" ] || die "no .spk in $dist"
    info="$(tar -xOf "$spk" INFO)"
    field() { sed -n "s/^$1=\"\(.*\)\"\$/\1/p" <<< "$info"; }
    version="$(field version)"
    [ "v$version" = "$tag" ] || die "$spk is version $version, not the release $tag"
    name="$(basename "$spk")"
    arch="${name%.spk}"
    arch="${arch##*-}"
    archs+=("$arch")
    mkdir -p "$site/$arch"
    # qinst is false because the install wizard asks for the media folder;
    # DSM skips the wizard of a package it may install quietly.
    jq --null-input --sort-keys \
        --arg version "$version" --arg dname "$(field displayname)" --arg desc "$(field description)" \
        --arg maintainer "$(field maintainer)" --arg maintainer_url "$(field maintainer_url)" \
        --arg distributor "$(field distributor)" --arg distributor_url "$(field distributor_url)" \
        --arg link "https://github.com/$repo/releases/download/$tag/$name" \
        --arg thumbnail "$base/icon-256.png" \
        --arg md5 "$(md5sum "$spk" | cut -d' ' -f1)" \
        --argjson size "$(wc -c < "$spk" | tr -d ' ')" \
        '{packages: [{package: "rabbit-ears", version: $version, dname: $dname, desc: $desc,
            maintainer: $maintainer, maintainer_url: $maintainer_url,
            distributor: $distributor, distributor_url: $distributor_url,
            link: $link, md5: $md5, size: $size, thumbnail: [$thumbnail],
            qinst: false, qstart: true, qupgrade: true, start: true, beta: false}]}' \
        > "$site/$arch/index.json"
done

list=""
for arch in "${archs[@]}"; do
    list+="      <li><code>$base/$arch/index.json</code> for $arch models</li>"$'\n'
done
while IFS= read -r line; do
    if [ "$line" = @SOURCES@ ]; then printf '%s' "$list"; else printf '%s\n' "$line"; fi
done < "$root/scripts/feed-index.html" | sed -e "s|@TAG@|$tag|g" -e "s|@REPO@|$repo|g" > "$site/index.html"
echo "$site"
