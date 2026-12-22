#!/bin/sh
# The one-line install (install/get.sh) against a release folder that tools/release-assets.sh made,
# with a stand-in install.sh that records how it was run. No root, network or systemd needed.
set -u
HERE=$(cd "$(dirname "$0")/.." && pwd)
if ! command -v curl >/dev/null; then echo "  --  test_get skipped (file:// needs curl)"; exit 0; fi
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "  ok  $1"; }
bad() { echo "[-] FAIL: $1"; fail=1; }

# a release v4.0.1-1 with an arm64 package only
mkdir -p "$T/pkg/harmony-ng-linux/install" "$T/rel"
echo v4.0.1-1 > "$T/pkg/harmony-ng-linux/RELEASE"
cat > "$T/pkg/harmony-ng-linux/install/install.sh" <<EOF
#!/bin/sh
echo "args: \$*" > "$T/ran"
if read -r line; then echo "stdin: \$line" >> "$T/ran"; else echo "stdin: none" >> "$T/ran"; fi
echo "Started."
EOF
tar -czf "$T/rel/harmony-ng-linux-arm64.tar.gz" -C "$T/pkg" harmony-ng-linux
sh "$HERE/tools/release-assets.sh" "$T/rel" Example-Org/harmony-ng-linux >/dev/null || bad "release-assets.sh"

G="$T/rel/get.sh"
grep -q '^  REPO=${HARMONY_LINUX_REPO:-Example-Org/harmony-ng-linux}$' "$G" &&
  grep -q 'github.com/Example-Org/harmony-ng-linux/releases/latest/download/get.sh' "$G" &&
  ! grep -q Harmony-NG/harmony-ng-linux "$G" && ok "get.sh defaults to the repository it is released from" ||
  bad "get.sh was not rewritten for its repository"
(cd "$T/rel" && sha256sum -c sha256sums.txt >/dev/null 2>&1) && grep -q ' get.sh$' "$T/rel/sha256sums.txt" &&
  ok "sha256sums.txt covers the packages and get.sh" || bad "sha256sums.txt"
sh "$HERE/tools/release-assets.sh" "$T/rel" 'not a repo' >/dev/null 2>&1 && bad "release-assets.sh took 'not a repo'" ||
  ok "release-assets.sh refuses a repository that is not owner/name"

run() { # MACHINE UID [args]: get.sh piped into sh, as the one-line install runs it
  _m=$1 _u=$2; shift 2
  rm -f "$T/ran"
  HARMONY_LINUX_RELEASE_BASE="file://$T/rel" HARMONY_LINUX_MACHINE=$_m HARMONY_LINUX_UID=$_u \
    sh -s -- "$@" < "$G" > "$T/out" 2>&1
}

run aarch64 0 --no-start
if [ $? = 0 ] && grep -qx 'args: --no-start' "$T/ran" 2>/dev/null && grep -qx 'stdin: none' "$T/ran" &&
   grep -q 'Installing harmony-ng-linux v4.0.1-1 (arm64)' "$T/out"; then
  ok "arm64: verified, unpacked, install.sh run with the options and without the script on stdin"
else bad "arm64 install"; cat "$T/out"; fi

run armv7l 0
[ $? != 0 ] && [ ! -e "$T/ran" ] && grep -q 'harmony-ng-linux-armhf.tar.gz' "$T/out" &&
  ok "armv7l: the armhf package, missing here: nothing installed" || { bad "armv7l"; cat "$T/out"; }

run armv6l 0
[ $? != 0 ] && [ ! -e "$T/ran" ] && grep -q 'ARMv7' "$T/out" && ok "armv6l: refused" || { bad "armv6l"; cat "$T/out"; }

run mips 0
[ $? != 0 ] && [ ! -e "$T/ran" ] && grep -q 'No package for this CPU' "$T/out" && ok "another CPU: refused" || bad "mips"

run aarch64 1000
[ $? != 0 ] && [ ! -e "$T/ran" ] && grep -q 'Run as root' "$T/out" && ok "not root: refused" || bad "not root"

cp "$T/rel/harmony-ng-linux-arm64.tar.gz" "$T/good.tgz"
printf 'x' >> "$T/rel/harmony-ng-linux-arm64.tar.gz"
run aarch64 0
[ $? != 0 ] && [ ! -e "$T/ran" ] && grep -q 'does not match' "$T/out" && ok "a changed package: refused, nothing run" ||
  { bad "changed package"; cat "$T/out"; }
cp "$T/good.tgz" "$T/rel/harmony-ng-linux-arm64.tar.gz"

# the download cut off half way: sh reads a partial script, which must do nothing
_n=$(wc -c < "$G")
rm -f "$T/ran"
head -c $((_n - 20)) "$G" | HARMONY_LINUX_RELEASE_BASE="file://$T/rel" HARMONY_LINUX_MACHINE=aarch64 HARMONY_LINUX_UID=0 \
  sh > "$T/out" 2>&1
[ ! -e "$T/ran" ] && ! grep -q Downloading "$T/out" && ok "a script cut short runs nothing" || bad "partial script ran"

[ "$fail" = 0 ] && echo "[+] test_get passed" || echo "[-] test_get FAILED"
exit "$fail"
