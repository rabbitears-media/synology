#!/usr/bin/env bash
# build-spk.sh <server version> <arch> <out dir>: writes
# <out dir>/rabbit-ears-<version>-<arch>.spk, the DSM package of that server
# release for arch, DSM's name for a CPU family (x86_64 or armv8), with the
# tools scripts/bundle.sh pins. <version> is the server version and the
# build number. Downloads are cached in $BUILD_DIR/cache (default
# build/cache) and checked against their SHA-256 before use. The same commit
# and inputs make the same bytes.
set -euo pipefail
cd "$(dirname "$0")/.."

usage="usage: build-spk.sh <server version> <arch> <out dir>"
server_version="${1:?$usage}"
arch="${2:?$usage}"
out="${3:?$usage}"
server_version="${server_version#v}"

die() { echo "error: $*" >&2; exit 1; }

# INFO's arch names the family and every platform in it that runs DSM 7.2,
# for a DSM that matches on the platform alone.
case "$arch" in
    x86_64)
        goarch=amd64
        platforms="x86_64 apollolake avoton braswell broadwell broadwellnk broadwellnkv2 broadwellntb"
        platforms+=" broadwellntbap bromolow coffeelake denverton epyc7002 epyc7003 epyc7003ntb geminilake"
        platforms+=" geminilakenk grantley icelaked kvmx64 purley r1000 r1000nk skylaked v1000 v1000nk"
        ;;
    armv8)
        goarch=arm64
        platforms="armv8 rtd1296 rtd1619 rtd1619b armada37xx"
        ;;
    *) die "arch must be x86_64 or armv8, not $arch" ;;
esac

tar=tar
command -v gtar >/dev/null && tar=gtar
grep -q 'GNU tar' <<< "$("$tar" --version 2>/dev/null)" || die "GNU tar is required (gtar on macOS)"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct)}"
# pack <dir> <archive> <members>...: a tar of members, the same bytes from
# the same files.
pack() {
    local dir="$1" archive="$2"
    shift 2
    "$tar" -C "$dir" --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner \
        --format=gnu -cf "$archive" "$@"
}

version="$server_version-$(scripts/build-number.sh)"
cache="${BUILD_DIR:-build}/cache"
stage="${BUILD_DIR:-build}/stage/$arch"
mkdir -p "$cache" "$out"
rm -rf "$stage"
mkdir -p "$stage/package/bin" "$stage/package/licenses" "$stage/spk"

# fetch <url> <sha256>: prints the cached path of url's file once its
# checksum matches.
fetch() {
    local file
    file="$cache/$2-$(basename "$1")"
    if [ ! -f "$file" ]; then
        curl --fail --silent --show-error --location --retry 3 --max-time 600 --output "$file.part" "$1"
        mv "$file.part" "$file"
    fi
    echo "$2  $file" | sha256sum --check --quiet - >&2 || { rm -f "$file"; die "checksum mismatch for $1"; }
    echo "$file"
}

base="https://github.com/rabbitears-media/server/releases/download/v$server_version"
name="rabbit-ears-server-v$server_version-linux-$goarch"
sums="$cache/SHA256SUMS-$server_version"
if [ ! -f "$sums" ]; then
    curl --fail --silent --show-error --location --retry 3 --max-time 60 --output "$sums.part" "$base/SHA256SUMS"
    mv "$sums.part" "$sums"
fi
sum="$(awk -v n="$name.tar.gz" '$2 == n { print $1 }' "$sums")"
[ -n "$sum" ] || die "SHA256SUMS of v$server_version lists no $name.tar.gz"
"$tar" -xzf "$(fetch "$base/$name.tar.gz" "$sum")" -C "$stage" "$name/rabbit-ears" "$name/LICENSE"
mv "$stage/$name/rabbit-ears" "$stage/package/bin/rabbit-ears"
mv "$stage/$name/LICENSE" "$stage/package/licenses/rabbit-ears.txt"

scripts/bundle.sh "$arch" "$cache" "$stage/package"

cp -R spk/package/. "$stage/package/"
pack "$stage/package" "$stage/package.tar" .
gzip -n -9 < "$stage/package.tar" > "$stage/spk/package.tgz"

cp -R spk/conf spk/scripts spk/WIZARD_UIFILES spk/PACKAGE_ICON.PNG spk/PACKAGE_ICON_256.PNG LICENSE "$stage/spk/"
chmod 0755 "$stage/spk/scripts/"*
sed -e "s/@VERSION@/$version/" -e "s/@ARCH@/$platforms/" \
    -e "s/@EXTRACTSIZE@/$(($(wc -c < "$stage/package.tar") / 1024))/" \
    -e "s/@CHECKSUM@/$(md5sum "$stage/spk/package.tgz" | cut -d' ' -f1)/" \
    spk/INFO.in > "$stage/spk/INFO"

spk="$out/rabbit-ears-$version-$arch.spk"
pack "$stage/spk" "$spk" INFO package.tgz scripts conf WIZARD_UIFILES PACKAGE_ICON.PNG PACKAGE_ICON_256.PNG LICENSE
echo "$spk"
