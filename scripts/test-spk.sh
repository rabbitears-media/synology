#!/usr/bin/env bash
# test-spk.sh <spk>...: checks each package's structure as DSM reads it: the
# outer tar's members, INFO's fields and checksum, the scripts (which DSM
# runs with bash as sh; BusyBox's sh too where it is installed), the JSON
# and port files, the icons, and package.tgz's static binaries for the arch.
set -euo pipefail

[ "$#" -gt 0 ] || { echo "usage: test-spk.sh <spk>..." >&2; exit 1; }
failures=0
fail() { echo "FAIL: $spk: $*" >&2; failures=$((failures + 1)); }

# info <key>: the value of INFO's key, unquoted.
info() { sed -n "s/^$1=\"\(.*\)\"\$/\1/p" "$dir/INFO"; }

png_size() {
    python3 -I -c 'import struct, sys
d = open(sys.argv[1], "rb").read(24)
print("%dx%d" % struct.unpack(">II", d[16:24]) if d[:8] == b"\x89PNG\r\n\x1a\n" else "not-png")' "$1"
}

for spk in "$@"; do
    dir="$(mktemp -d)"
    trap 'rm -rf "$dir"' EXIT
    members="$(tar -tf "$spk" | sed 's|^\./||; s|/$||' | sort)"
    for m in INFO package.tgz PACKAGE_ICON.PNG PACKAGE_ICON_256.PNG LICENSE conf/privilege conf/resource \
        WIZARD_UIFILES/install_uifile scripts/start-stop-status scripts/preinst scripts/postinst \
        scripts/preuninst scripts/postuninst scripts/preupgrade scripts/postupgrade; do
        grep -qx "$m" <<< "$members" || fail "the outer tar has no $m"
    done
    tar -xf "$spk" -C "$dir"

    for key in package version os_min_ver arch displayname description maintainer dsmuidir dsmappname \
        adminport checksum extractsize; do
        [ -n "$(info "$key")" ] || fail "INFO has no $key"
    done
    if grep -qvE '^[a-z_]+="[^"]*"$' "$dir/INFO"; then fail "INFO has a line that is not key=\"value\""; fi
    [ "$(info package)" = rabbit-ears ] || fail "INFO package is $(info package)"
    [[ "$(info version)" =~ ^[0-9]+(\.[0-9]+)*-[0-9]+$ ]] || fail "INFO version $(info version) is not <x.y.z>-<build>"
    [[ "$(info os_min_ver)" =~ ^7\.[0-9]+-[0-9]+$ ]] || fail "INFO os_min_ver $(info os_min_ver) is not 7.x-<build>"
    [ "$(md5sum "$dir/package.tgz" | cut -d' ' -f1)" = "$(info checksum)" ] || fail "INFO checksum is not package.tgz's md5"
    family="$(info arch | cut -d' ' -f1)"
    case "$family" in
        x86_64) elf_arch=x86-64 ;;
        armv8) elf_arch=aarch64 ;;
        *) fail "INFO arch starts with $family, not x86_64 or armv8"; elf_arch=none ;;
    esac
    [[ "$spk" == *"-$(info version)-$family.spk" ]] || fail "the file name does not end in -$(info version)-$family.spk"

    for s in "$dir"/scripts/*; do
        name="${s#"$dir"/}"
        [ -x "$s" ] || fail "$name is not executable"
        [ "$(head -n 1 "$s")" = '#!/bin/sh' ] || fail "$name does not start with #!/bin/sh"
        bash --posix -n "$s" || fail "$name does not parse under bash --posix"
        if command -v busybox >/dev/null; then busybox sh -n "$s" || fail "$name does not parse under BusyBox sh"; fi
        shellcheck --shell=sh "$s" || fail "$name fails shellcheck"
    done

    for j in conf/privilege conf/resource WIZARD_UIFILES/install_uifile; do
        jq -e . "$dir/$j" >/dev/null || fail "$j is not JSON"
    done
    [ "$(jq -r '.defaults["run-as"]' "$dir/conf/privilege")" = package ] || fail "conf/privilege does not run as package"
    user="$(jq -r .username "$dir/conf/privilege")"
    jq -e --arg u "$user" '.["data-share"].shares | all(.permission.ro == [$u])' "$dir/conf/resource" >/dev/null ||
        fail "data-share does not grant $user read-only access"
    share_key="$(jq -r '.["data-share"].shares[0].name' "$dir/conf/resource" | sed -n 's/^{{\(.*\)}}$/\1/p')"
    jq -e --arg k "$share_key" '[.. | objects | select(.key? == $k)] | length == 1' "$dir/WIZARD_UIFILES/install_uifile" >/dev/null ||
        fail "the install wizard does not ask for {{$share_key}}, which data-share names"

    [ "$(png_size "$dir/PACKAGE_ICON.PNG")" = 64x64 ] || fail "PACKAGE_ICON.PNG is not a 64x64 PNG"
    [ "$(png_size "$dir/PACKAGE_ICON_256.PNG")" = 256x256 ] || fail "PACKAGE_ICON_256.PNG is not a 256x256 PNG"

    mkdir "$dir/package"
    tar -xzf "$dir/package.tgz" -C "$dir/package"
    extracted="$(python3 -I -c 'import os, sys
print(sum(os.lstat(os.path.join(d, f)).st_size for d, _, fs in os.walk(sys.argv[1]) for f in fs) // 1024)' "$dir/package")"
    # INFO's figure is the uncompressed tar's, headers included; the files'
    # own bytes only have to be close.
    [ "$((extracted * 100 / $(info extractsize)))" -ge 95 ] && [ "$((extracted * 100 / $(info extractsize)))" -le 105 ] ||
        fail "INFO extractsize $(info extractsize) KiB is not package.tgz's $extracted KiB"
    for f in rabbit-ears ffmpeg ffprobe busybox; do
        p="$dir/package/bin/$f"
        [ -x "$p" ] && [ ! -L "$p" ] || { fail "package.tgz has no executable bin/$f"; continue; }
        elf="$(file -b "$p")"
        [[ "$elf" == *"$elf_arch"* ]] || fail "bin/$f is not $elf_arch: $elf"
        [[ "$elf" == *"statically linked"* || "$elf" == *"static-pie linked"* ]] || fail "bin/$f is not static: $elf"
    done
    for f in pkill nice; do
        [ "$(readlink "$dir/package/bin/$f")" = busybox ] || fail "bin/$f does not link to busybox"
    done
    for f in rabbit-ears.txt ffmpeg.txt busybox.txt ffmpeg-versions.json; do
        [ -s "$dir/package/licenses/$f" ] || fail "package.tgz has no licenses/$f"
    done
    protocol_file="$(jq -r '.["port-config"]["protocol-file"]' "$dir/conf/resource")"
    sc="$dir/package/$protocol_file"
    [ -f "$sc" ] || fail "package.tgz has no $protocol_file, which port-config names"
    if [ -f "$sc" ] && ! python3 -I -c 'import configparser, sys
c = configparser.ConfigParser(); c.read(sys.argv[1])
s = c[c.sections()[0]]
assert s["dst.ports"].strip("\"").startswith(sys.argv[2] + "/"), s["dst.ports"]' "$sc" "$(info adminport)"; then
        fail "$protocol_file does not open the admin port $(info adminport)"
    fi
    jq -e --arg app "$(info dsmappname)" --arg port "$(info adminport)" \
        '.[".url"][$app] | .port == $port and .type == "url"' "$dir/package/$(info dsmuidir)/config" >/dev/null ||
        fail "$(info dsmuidir)/config has no url entry $(info dsmappname) on port $(info adminport)"
    for size in 16 24 32 48 64 72 256; do
        [ "$(png_size "$dir/package/ui/images/icon_$size.png")" = "${size}x$size" ] || fail "ui/images/icon_$size.png is not ${size}x$size"
    done
    rm -rf "$dir"
    trap - EXIT
done

[ "$failures" -eq 0 ] || { echo "$failures failure(s)" >&2; exit 1; }
echo "ok: $# package(s)"
