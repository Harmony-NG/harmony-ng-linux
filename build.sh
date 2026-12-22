#!/bin/sh
# Build hub_daemon, hub_fetch, hub_btstack and hub_rf for this Linux host (or for the CPU of CC, a cross
# compiler such as aarch64-linux-gnu-gcc) from the harmony-ng core in core/, with this project's
# IR backend (src/ir_lirc.c) and platform answers (src/platform_linux.h).
#
#   ./build.sh                               # host gcc
#   CC=aarch64-linux-gnu-gcc ./build.sh      # cross compiler
#
#   HARMONY_RELEASE=v4.0.1-2   a release: core's tag and this project's release number of it (CI
#                              sets it from a release tag); the build reports it to online updates
#   HARMONY_LINUX_REPO=o/n     the repository whose ota branch and release pages online updates use
#                              (default: $GITHUB_REPOSITORY, else Harmony-NG/harmony-ng-linux)
#   OTA_EXTRA_PUBKEY=0x..,...  a test's signing key in place of src/ota_pubkey.txt
#
# Output: build/output (hub_daemon, hub_fetch, hub_btstack, hub_ota_verify, lib/libbearssl.so.0, and
# CORE_VERSION: core's tag; hub_rf with a core that builds it, harmony-ng#953; OTA_PLATFORM, the
# update platform, when the build has online updates).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
CORE="$HERE/core"
[ -f "$CORE/build/compile_all.sh" ] || {
  echo "core/ is empty: run 'git submodule update --init' first." >&2; exit 1; }
grep -q 'HOST_OUT' "$CORE/build/compile_all.sh" || {
  echo "core/ has no host build target (compile_all.sh host): update the submodule." >&2; exit 1; }

# A 32-bit target (armhf) gets 64-bit time_t and file offsets, as Debian 13 and Ubuntu 24.04 compilers
# already do; an older one (Raspberry Pi OS 12) does not, and its time_t ends in 2038. compile_all.sh
# takes no CFLAGS for every program, so a wrapper compiler adds them.
CC=${CC:-gcc}
if [ "$(printf '__SIZEOF_POINTER__ _TIME_BITS\n' | "$CC" -E -P -x c - 2>/dev/null | tr -d ' ')" = 4_TIME_BITS ]; then
  mkdir -p "$HERE/build"
  _real=$(command -v "$CC")
  printf '#!/bin/sh\nexec "%s" -D_FILE_OFFSET_BITS=64 -D_TIME_BITS=64 "$@"\n' "$_real" > "$HERE/build/cc-time64-gcc"
  chmod +x "$HERE/build/cc-time64-gcc"
  # core finds strip and readelf next to the compiler by name
  case "$_real" in *gcc) _pre=${_real%gcc} ;; *) _pre= ;; esac
  for _t in strip readelf; do ln -sf "$(command -v "$_pre$_t")" "$HERE/build/cc-time64-$_t"; done
  echo "[-] $CC: 32-bit without 64-bit time_t by default: adding -D_TIME_BITS=64 -D_FILE_OFFSET_BITS=64"
  CC="$HERE/build/cc-time64-gcc"
fi
export CC

# the core release these programs are built from: install.sh fetches that release's web UI
_ver=$(git -C "$CORE" describe --tags --always 2>/dev/null || echo unknown)

# Online updates (src/platform_linux.h): the repository, and the release number of a release
REPO=${HARMONY_LINUX_REPO:-${GITHUB_REPOSITORY:-Harmony-NG/harmony-ng-linux}}
case "$REPO" in
  */*/*|/*|*/|*[!A-Za-z0-9._/-]*) echo "HARMONY_LINUX_REPO '$REPO' is not owner/name." >&2; exit 1 ;;
  */*) ;;
  *) echo "HARMONY_LINUX_REPO '$REPO' is not owner/name." >&2; exit 1 ;;
esac
_rev=""
if [ -n "${HARMONY_RELEASE:-}" ]; then
  _rev=${HARMONY_RELEASE#"$_ver"-}
  case "$HARMONY_RELEASE:$_rev" in
    "$_ver"-*:[1-9]|"$_ver"-*:[1-9]*[0-9]) ;;
    *) echo "HARMONY_RELEASE $HARMONY_RELEASE is not <core's tag>-<number> (core is $_ver)." >&2; exit 1 ;;
  esac
  case "$_rev" in *[!0-9]*) echo "HARMONY_RELEASE $HARMONY_RELEASE: '$_rev' is not a number." >&2; exit 1 ;; esac
fi
# core takes a host build's update platform and source (harmony-ng#934) and release number (#960)
_ota=""
if grep -q PLATFORM_OTA_REVISION "$CORE/payload/source/ota_source.h" 2>/dev/null; then
  _ota=1
else
  echo "[!] core has no host build release numbers (ota_source.h, harmony-ng#960): no online updates in this build"
fi
# literal quotes in FLAGS: C strings, as compile_all.sh passes them on
# shellcheck disable=SC2089
FLAGS="-DHARMONY_PLATFORM_OVERRIDE=\"$HERE/src/platform_linux.h\" -DHARMONY_LINUX_REPO=\"$REPO\""
[ -z "$_ota" ] || FLAGS="$FLAGS -DHARMONY_LINUX_OTA=1"
[ -z "$_rev" ] || FLAGS="$FLAGS -DPLATFORM_OTA_REVISION=\"$_rev\""
# Room a Hub's flash and RAM do not have: more devices, activities, users and sessions (core's
# #ifndef limits, harmony-ng#1010; struct activity_inventory grows from about 1 MB to about 5.4 MB,
# heap-allocated). A config with more devices or activities, restored onto a Hub, keeps the first
# ones. RF remotes still get only the first 24 activities (core's RF_MAX_ACTIVITIES, rf_proto.h:
# the remote's own limit; docs/rf-remotes.md). -O2 over core's -Os (the later -O counts): speed
# over size, a Linux box has the space.
if grep -q '#ifndef MAX_IR_DEVICES' "$CORE/payload/source/config_store.h" 2>/dev/null; then
  FLAGS="$FLAGS -O2 -DMAX_IR_DEVICES=256 -DMAX_IR_COMMANDS=2048 -DMAX_ACTIVITIES=64 -DMAX_ACTIVITY_STEPS=128"
  FLAGS="$FLAGS -DMAX_HTTP_USERS=64 -DMAX_AUTH_SESSIONS=128 -DMAX_DISCOVERED=64"
fi

IR_SRC="$HERE/src/ir_lirc.c" \
HOST_OUT="$HERE/build/output" \
EXTRA_CFLAGS="$FLAGS" \
  sh "$CORE/build/compile_all.sh" host

# hub_ota_verify (install/update.sh): core's signed-manifest check for this platform, with core's
# release keys and harmony-ng-linux's (src/ota_pubkey.txt: 64 hex characters)
CORE_SRC="$CORE/payload/source"
_key=${OTA_EXTRA_PUBKEY:-}
if [ -z "$_key" ]; then
  _hex=$(tr -d ' \t\r\n' < "$HERE/src/ota_pubkey.txt")
  case "$_hex" in *[!0-9a-f]*|"") echo "src/ota_pubkey.txt is not a public key (64 hex characters)." >&2; exit 1 ;; esac
  [ ${#_hex} = 64 ] || { echo "src/ota_pubkey.txt is not a public key (64 hex characters)." >&2; exit 1; }
  _key=$(echo "$_hex" | sed 's/../0x&,/g; s/,$//')
fi
# FLAGS split into one word per flag, as compile_all.sh does (the quotes in it stay: C strings)
# shellcheck disable=SC2086,SC2090
"$CC" -Os -Wall -s -DNDEBUG -I"$CORE_SRC" $FLAGS -DOTA_EXTRA_PUBKEY="$_key" \
  -o "$HERE/build/output/hub_ota_verify" "$HERE/src/ota_verify_main.c" \
  "$CORE_SRC/ota_verify.c" "$CORE_SRC/sha256.c" "$CORE_SRC/tweetnacl.c" "$CORE_SRC/cJSON.c"
if [ -n "$_ota" ]; then
  # the update platform a release publishes this package for (tools/ota-publish.sh), as the
  # compiler sees it in platform_linux.h
  printf '#include "platform_linux.h"\nPLATFORM_OTA_PLATFORM\n' | "$CC" -E -P -I"$HERE/src" -x c - | tail -n 1 | tr -d '" ' \
    > "$HERE/build/output/OTA_PLATFORM"
else
  rm -f "$HERE/build/output/OTA_PLATFORM"
fi

echo "$_ver" > "$HERE/build/output/CORE_VERSION"
echo "[+] Built into build/output ($_ver${_rev:+, release $_ver-$_rev}${_ota:+, online updates from $REPO})"
