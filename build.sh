#!/bin/sh
# Build hub_daemon, hub_fetch, hub_btstack and hub_rf for this Linux host (or for the CPU of CC, a cross
# compiler such as aarch64-linux-gnu-gcc) from the harmony-ng core in core/, with this project's
# IR backend (src/ir_lirc.c) and platform answers (src/platform_linux.h).
#
#   ./build.sh                               # host gcc
#   CC=aarch64-linux-gnu-gcc ./build.sh      # cross compiler
#
# Output: build/output (hub_daemon, hub_fetch, hub_btstack, lib/libbearssl.so.0, and CORE_VERSION:
# core's tag; hub_rf with a core that builds it, harmony-ng#953).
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

IR_SRC="$HERE/src/ir_lirc.c" \
HOST_OUT="$HERE/build/output" \
EXTRA_CFLAGS="-DHARMONY_PLATFORM_OVERRIDE=\"$HERE/src/platform_linux.h\"" \
  sh "$CORE/build/compile_all.sh" host
# the core release these programs are built from: install.sh fetches that release's web UI
_ver=$(git -C "$CORE" describe --tags --always 2>/dev/null || echo unknown)
echo "$_ver" > "$HERE/build/output/CORE_VERSION"
echo "[+] Built into build/output ($_ver)"
