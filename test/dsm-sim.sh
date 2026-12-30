#!/bin/sh
# dsm-sim.sh <spk>: run as root in a BusyBox container, installs the package
# the way DSM 7 lays one out and drives its scripts as DSM does, as the
# package user, then upgrades and uninstalls it. Exits non-zero on the
# first step that misbehaves.
set -eu

SPK="$1"
PKG=rabbit-ears
PORT=8477
APPSTORE=/volume1/@appstore/$PKG
APPDATA=/volume1/@appdata/$PKG
HOME_DIR=/volume1/@apphome/$PKG
ROOT=/var/packages/$PKG

step() { echo "--- $*"; }
fail() { echo "FAIL: $*" >&2; [ -f "$APPDATA/$PKG.log" ] && tail -n 30 "$APPDATA/$PKG.log" >&2; exit 1; }

# as_pkg <script> <args>: runs a package script as DSM does, as the package
# user with DSM's environment, and prints its exit code; the script's own
# output goes to stderr.
as_pkg() {
    script="$1"
    shift
    set +e
    su -s /bin/sh "$PKG" -c "cd / && \
        SYNOPKG_PKGNAME=$PKG SYNOPKG_PKGVER=$VERSION SYNOPKG_PKGDEST=$ROOT/target \
        SYNOPKG_PKGVAR=$ROOT/var SYNOPKG_PKGHOME=$ROOT/home SYNOPKG_PKGINST_TEMP_DIR=$ROOT/target \
        SYNOPKG_PKG_STATUS=${STATUS:-} SYNOPKG_DSM_VERSION_MAJOR=7 SYNOPKG_DSM_VERSION_MINOR=2 \
        SYNOPKG_DSM_VERSION_BUILD=72806 SYNOPKG_DSM_ARCH=$ARCH SYNOPKG_TEMP_LOGFILE=/tmp/$PKG-msg \
        PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/syno/sbin:/usr/syno/bin:/usr/local/sbin:/usr/local/bin \
        $ROOT/scripts/$script $*" >&2
    code=$?
    set -e
    echo "$code"
}

expect() {
    got="$(as_pkg "$2" "$3")"
    [ "$got" = "$1" ] || fail "$2 $3 exited $got, expected $1"
}

healthy() {
    i=0
    while [ "$i" -lt 20 ]; do
        wget -q -O /dev/null "http://127.0.0.1:$PORT/api/v2/health" && return 0
        sleep 1
        i=$((i + 1))
    done
    return 1
}

install_payload() {
    rm -rf "$ROOT/scripts" "$ROOT/conf" "$APPSTORE"
    mkdir -p "$ROOT/scripts" "$ROOT/conf" "$APPSTORE"
    work="$(mktemp -d)"
    tar -xf "$SPK" -C "$work"
    cp -R "$work/scripts/." "$ROOT/scripts/"
    cp -R "$work/conf/." "$ROOT/conf/"
    cp "$work/INFO" "$ROOT/INFO"
    tar -xzf "$work/package.tgz" -C "$APPSTORE"
    rm -rf "$work"
    chown -R "$PKG:$PKG" "$APPSTORE"
}

step "lay out DSM's package folders"
work="$(mktemp -d)"
tar -xf "$SPK" -C "$work" INFO
VERSION="$(sed -n 's/^version="\(.*\)"$/\1/p' "$work/INFO")"
# INFO's arch is the family, then its platforms; DSM names the platform.
ARCH="$(sed -n 's/^arch="[^ ]* \([^ "]*\).*"$/\1/p' "$work/INFO")"
adduser -D -H -h "$HOME_DIR" -s /bin/sh "$PKG" 2>/dev/null || true
mkdir -p "$ROOT" "$APPDATA" "$HOME_DIR"
chown "$PKG:$PKG" "$APPDATA" "$HOME_DIR"
ln -sfn "$APPSTORE" "$ROOT/target"
ln -sfn "$APPDATA" "$ROOT/var"
ln -sfn "$HOME_DIR" "$ROOT/home"

step "install $VERSION ($ARCH)"
STATUS=INSTALL
mkdir -p "$ROOT/scripts"
tar -xf "$SPK" -C "$work" scripts
cp -R "$work/scripts/." "$ROOT/scripts/"
expect 0 preinst install
install_payload
expect 0 postinst install

step "bundled ffmpeg runs and has libx264 and libx265"
encoders="$("$APPSTORE/bin/ffmpeg" -hide_banner -encoders)" || fail "bundled ffmpeg does not run"
echo "$encoders" | grep -q libx264 || fail "bundled ffmpeg has no libx264"
echo "$encoders" | grep -q libx265 || fail "bundled ffmpeg has no libx265"
"$APPSTORE/bin/ffprobe" -version >/dev/null || fail "bundled ffprobe does not run"
"$APPSTORE/bin/nice" -n 19 "$APPSTORE/bin/ffmpeg" -version >/dev/null || fail "bundled nice does not run ffmpeg"

step "a server that cannot start is reported, and left stopped"
STATUS=
rm -f "/tmp/$PKG-msg"
httpd -f -p "$PORT" -h /tmp &
holder=$!
sleep 1
expect 1 start-stop-status start
grep -q "did not start" "/tmp/$PKG-msg" || fail "a failed start wrote no message for Package Center"
expect 3 start-stop-status status
[ -e "$APPDATA/$PKG.pid" ] && fail "a failed start left a pid file"
kill "$holder"
wait "$holder" 2>/dev/null || true

step "start"
expect 3 start-stop-status status
expect 0 start-stop-status start
healthy || fail "no health answer on port $PORT after start"
expect 0 start-stop-status status
expect 0 start-stop-status start
[ -f "$APPDATA/$PKG.db" ] || fail "no database in the package's var folder"
[ -s "$APPDATA/$PKG.log" ] || fail "the server wrote no log in the package's var folder"
expect 0 start-stop-status prestart
expect 0 start-stop-status prestop

step "the server finds the bundled ffmpeg first"
pid="$(cat "$APPDATA/$PKG.pid")"
# A container's root lacks the ptrace right /proc/<pid>/environ needs; the
# server's own user has it.
su -s /bin/sh "$PKG" -c "tr '\\000' '\\n' < /proc/$pid/environ" | grep -q "^PATH=$ROOT/target/bin:" ||
    fail "the server's PATH does not start with the package's bin"

step "the README's recovery command reaches the server's database"
wget -q -O /dev/null --header 'Content-Type: application/json' \
    --post-data '{"serverName":"NAS","name":"Admin","email":"admin@example.com","password":"sim-password","deviceName":"dsm-sim","platform":"web"}' \
    "http://127.0.0.1:$PORT/api/v2/setup" || fail "first-run setup failed"
reset="$(su -s /bin/sh "$PKG" -c "env RABBIT_EARS_DB=$ROOT/var/$PKG.db $ROOT/target/bin/$PKG reset-password admin@example.com" 2>&1)" ||
    fail "reset-password: $reset"
echo "$reset" | grep -q '^Temporary password for Admin: ' || fail "reset-password: $reset"

step "stop"
began="$(date +%s)"
expect 0 start-stop-status stop
[ "$(($(date +%s) - began))" -lt 10 ] || fail "stop took 10 s or more"
expect 3 start-stop-status status
kill -0 "$pid" 2>/dev/null && fail "server $pid still runs after stop"
expect 0 start-stop-status stop

step "a stale pid file is not a running server"
su -s /bin/sh "$PKG" -c "echo 1 > $APPDATA/$PKG.pid"
expect 3 start-stop-status status

step "upgrade keeps the data"
expect 0 start-stop-status start
healthy || fail "no health answer before upgrade"
expect 0 start-stop-status stop
STATUS=UPGRADE
expect 0 preupgrade upgrade
expect 0 preuninst upgrade
expect 0 postuninst upgrade
expect 0 preinst upgrade
install_payload
expect 0 postinst upgrade
expect 0 postupgrade upgrade
[ -f "$APPDATA/$PKG.db" ] || fail "the database is gone after upgrade"
STATUS=
expect 0 start-stop-status start
healthy || fail "no health answer after upgrade"
expect 0 start-stop-status stop

step "uninstall"
STATUS=UNINSTALL
expect 0 preuninst uninstall
expect 0 postuninst uninstall

echo "ok: $VERSION ($ARCH)"
