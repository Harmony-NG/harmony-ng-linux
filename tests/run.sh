#!/bin/sh
# This project's unit tests, with AddressSanitizer and UBSan, against the core headers in core/:
#   tests/test_ir_lirc.c        the LIRC IR backend through FIFOs
#   tests/test_platform_linux.c the platform answers
#   tests/test_harmony_video.py camera pictures for a screen remote, with a fake ffmpeg and hub_rf
#   tests/test_get.sh           the one-line install (install/get.sh, tools/release-assets.sh)
#   tests/test_wifi.sh          the image's Wi-Fi from Imager (image/harmony-ng-wifi.py)
#   tests/test_release_tools.sh the release automation's decisions (tools/release-lib.sh)
#   tests/test_linux_tools.sh   the opt-in helpers (install/flash_rf_dongle.sh, install/setup_failover.sh)
#   tests/test_update.sh        online updates end to end: a release published by tools/ota-publish.sh,
#                               installed by install/update.sh
# and that every file descriptor src/ opens is close-on-exec (plugins are children of hub_daemon).
#
#   tests/run.sh                                                   # host gcc
#   CC=arm-linux-gnueabihf-gcc RUN="qemu-arm -L /usr/arm-linux-gnueabihf" tests/run.sh
#
# RUN runs the tests for another CPU (an emulator); LeakSanitizer cannot run under one, so it is off.
set -eu
CC=${CC:-gcc}
RUN=${RUN:-}
[ -z "$RUN" ] || export ASAN_OPTIONS="detect_leaks=0${ASAN_OPTIONS:+:$ASAN_OPTIONS}"
HERE=$(cd "$(dirname "$0")/.." && pwd)
OUT="$HERE/build/tests"
mkdir -p "$OUT"
CORE_INC="$HERE/core/payload/source"
[ -f "$CORE_INC/ir_i2s.h" ] || { echo "core/ is empty: git submodule update --init" >&2; exit 1; }
CFLAGS="-Wall -Wextra -Werror -Werror=implicit-function-declaration -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all"
# as build.sh: a 32-bit compiler without 64-bit time_t and file offsets by default gets them, so the
# tests run what ships (a 32-bit readdir also fails with EOVERFLOW under qemu on a 64-bit host)
if [ "$(printf '__SIZEOF_POINTER__ _TIME_BITS\n' | $CC -E -P -x c - 2>/dev/null | tr -d ' ')" = 4_TIME_BITS ]; then
  CFLAGS="$CFLAGS -D_FILE_OFFSET_BITS=64 -D_TIME_BITS=64"
fi
fail=0

$CC $CFLAGS -pthread -I"$CORE_INC" -o "$OUT/test_ir_lirc" "$HERE/tests/test_ir_lirc.c" "$HERE/src/ir_lirc.c"
$RUN "$OUT/test_ir_lirc" || fail=1

$CC $CFLAGS -I"$HERE/src" -o "$OUT/test_platform_linux" "$HERE/tests/test_platform_linux.c"
$RUN "$OUT/test_platform_linux" || fail=1
python3 "$HERE/tests/test_harmony_video.py" || fail=1
# ... and a build with online updates (build.sh, when core takes them)
$CC $CFLAGS -DHARMONY_LINUX_OTA=1 -DHARMONY_LINUX_REPO='"Example-Org/harmony-ng-linux"' -I"$HERE/src" \
  -o "$OUT/test_platform_linux_ota" "$HERE/tests/test_platform_linux.c"
$RUN "$OUT/test_platform_linux_ota" || fail=1

# open(), socket(), pipe() without O_CLOEXEC / SOCK_CLOEXEC / pipe2(..., O_CLOEXEC)
leaks=$(grep -nE '\b(open|socket|pipe)\(' "$HERE"/src/*.c | grep -v CLOEXEC || true)
if [ -n "$leaks" ]; then echo "[-] FAIL: not close-on-exec:"; echo "$leaks"; fail=1; else echo "  ok  every fd in src/ is close-on-exec"; fi

# the one-line install against a release folder (a shell test: runs on this machine, not under RUN)
sh "$HERE/tests/test_get.sh" || fail=1
sh "$HERE/tests/test_wifi.sh" || fail=1
# the release automation's decisions (tools/release-lib.sh)
sh "$HERE/tests/test_release_tools.sh" || fail=1
# the opt-in helpers: argument checks and dry runs
bash "$HERE/tests/test_linux_tools.sh" || fail=1
# online updates (tools/ota-publish.sh, install/update.sh), built with the host compiler (HOSTCC)
sh "$HERE/tests/test_update.sh" || fail=1

[ "$fail" = 0 ] && echo "[+] all tests passed" || echo "[-] tests FAILED"
exit "$fail"
