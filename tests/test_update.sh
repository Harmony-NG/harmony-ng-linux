#!/bin/sh
# Online updates end to end, in a temporary folder: release folders published by
# tools/ota-publish.sh with a test key (core's tools/ota_sign.c), installed by install/update.sh
# with hub_ota_verify built with that key, systemctl, udevadm and systemd-run replaced, the
# hub_daemon API a folder of files (file://). Checks:
#   versions: 4.0.1 < 4.0.1-1 < 4.0.1-2 < 4.0.2-1, and a release newer than the installed one
#   ota-publish.sh: a folder per package with online updates, refusing another release, core or key
#   check: the published release, latest_version and the flag
#   apply: the new files, hub_rf and its unit and rule, and the web UI in place, the old ones kept,
#          the release recorded
#   a file changed after signing, a manifest for another platform, another key: nothing installed
#   a release whose hub_daemon does not come up: the old one back, state=failed
# Needs a host compiler (HOSTCC, default cc), curl and sha256sum. HARMONY_CORE: another core
# checkout. Skipped when core has no host build release numbers (ota_source.h, harmony-ng#960).
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
CORE=${HARMONY_CORE:-$HERE/core}
CORE_SRC="$CORE/payload/source"
HOSTCC=${HOSTCC:-cc}
if ! grep -q PLATFORM_OTA_REVISION "$CORE_SRC/ota_source.h"; then
  echo "  --  test_update skipped: core has no host build release numbers (ota_source.h, harmony-ng#960)"
  exit 0
fi
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "  ok  $1"; }
bad() { echo "[-] FAIL: $1"; fail=1; }
check() { if eval "$1"; then ok "$2"; else bad "$2"; fi; }

# --- tools: the signer, two key pairs, the verifier with the first key ------------------------
"$HOSTCC" -O2 -I"$CORE_SRC" -o "$T/ota_sign" "$CORE/tools/ota_sign.c" "$CORE_SRC/tweetnacl.c"
"$T/ota_sign" keygen > "$T/key"
SECRET=$(sed -n 2p "$T/key")
PUB=$(grep '{ 0x' "$T/key" | grep -o '0x[0-9a-f][0-9a-f]' | paste -sd, -)
PUBHEX=$(OTA_SIGNING_KEY="$SECRET" "$T/ota_sign" pubkey)
"$T/ota_sign" keygen > "$T/key2"
SECRET2=$(sed -n 2p "$T/key2")
"$HOSTCC" -O2 -w -I"$CORE_SRC" -DHARMONY_PLATFORM_OVERRIDE="\"$HERE/src/platform_linux.h\"" -DHARMONY_LINUX_OTA=1 \
  -DHARMONY_LINUX_REPO='"Example-Org/harmony-ng-linux"' -DOTA_EXTRA_PUBKEY="$PUB" -o "$T/hub_ota_verify" \
  "$HERE/src/ota_verify_main.c" "$CORE_SRC/ota_verify.c" "$CORE_SRC/sha256.c" "$CORE_SRC/tweetnacl.c" "$CORE_SRC/cJSON.c"
PLAT=$("$T/hub_ota_verify" --platform)
echo "[-] online updates, platform $PLAT"
check '[ "$("$T/hub_ota_verify" --source)" = "https://raw.githubusercontent.com/Example-Org/harmony-ng-linux/ota/$PLAT" ] &&
       [ "$("$T/hub_ota_verify" --releases)" = "https://github.com/Example-Org/harmony-ng-linux/releases" ]' \
  "hub_ota_verify: the update source and release pages of the build's repository"

# --- the installed system: release 4.0.1-1 ----------------------------------------------------
H="$T/data"; W="$T/www"; U="$T/units"; UD="$T/udev"; A="$T/api"
mkdir -p "$H/bin" "$H/lib" "$W" "$U" "$UD" "$A/api" "$T/fake"
fake_daemon() { printf '#!/bin/sh\necho %s\n' "$1"; }  # prints the version it "runs"
fake_daemon 4.0.1 > "$H/bin/hub_daemon"
for f in hub_fetch hub_btstack hub_btstack_run.sh safe_reboot.sh; do echo "old $f" > "$H/bin/$f"; done
cp "$T/hub_ota_verify" "$H/bin/"
cp "$HERE/install/update.sh" "$H/update.sh"
chmod 755 "$H/bin/"* "$H/update.sh"
echo old > "$H/lib/libbearssl.so.0"
echo 4.0.1-1 > "$H/VERSION"
echo v4.0.1-1 > "$H/RELEASE"
echo "old ui" > "$W/index.html"
echo "old unit" > "$U/hub_daemon.service"; echo "old unit" > "$U/hub_btstack.service"
echo '{"busy":false,"sending":false,"queued":null}' > "$A/api/activity"
printf '{"ok":true,"version":"4.0.1"}' > "$A/api/system-info"
# systemctl restart: the "new" hub_daemon answers with the version it prints (nothing: it does not start)
cat > "$T/fake/systemctl" <<EOF
#!/bin/sh
echo "\$*" >> "$T/systemctl.log"
case "\$1" in
  restart) v=\$("$H/bin/hub_daemon"); if [ -n "\$v" ]; then printf '{"ok":true,"version":"%s"}' "\$v" > "$A/api/system-info"; else rm -f "$A/api/system-info"; fi ;;
esac
exit 0
EOF
printf '#!/bin/sh\nexit 0\n' > "$T/fake/udevadm"
chmod 755 "$T/fake/systemctl" "$T/fake/udevadm"

export HARMONY_DIR="$H" HARMONY_WWW="$W" HARMONY_UNIT_DIR="$U" HARMONY_UDEV_DIR="$UD" HARMONY_API="file://$A" \
  HARMONY_SYSTEMCTL="$T/fake/systemctl" HARMONY_UDEVADM="$T/fake/udevadm" HARMONY_SYSTEMD_RUN=/nonexistent \
  HARMONY_UPDATE_DETACHED=1 HARMONY_UPDATE_STATE="$T/state" HARMONY_UPDATING_FLAG="$T/flag" HARMONY_UPDATE_LOCK="$T/lock" \
  HARMONY_APPLY_LOG="$T/log" UPDATE_HEALTH_SECS=4 UPDATE_ACTIVITY_WAIT_SECS=10 HARMONY_UPDATE_RUN=run-1

# --- versions ---------------------------------------------------------------------------------
# the script's own functions, without running a command
sed -n '/^clean_version()/,/^}/p; /^is_newer()/,/^}/p' "$HERE/install/update.sh" > "$T/vfuncs.sh"
. "$T/vfuncs.sh"
check '[ "$(clean_version v4.0.1-2)" = 4.0.1-2 ] && [ "$(clean_version 4.0.1)" = 4.0.1 ] && ! clean_version 4.0.1- && ! clean_version 4.0.1-x && ! clean_version 4.0.1-2-3 && ! clean_version 4..1' \
  "versions: x.y.z and x.y.z-N, nothing else"
check 'is_newer 4.0.1-1 4.0.1 && is_newer 4.0.1-2 4.0.1-1 && is_newer 4.0.2-1 4.0.1-9 && is_newer 4.0.10-1 4.0.9-1 &&
       ! is_newer 4.0.1-1 4.0.1-1 && ! is_newer 4.0.1-1 4.0.1-2 && ! is_newer 4.0.1 4.0.1-1 && ! is_newer 4.0.1-9 4.0.2-1' \
  "versions: 4.0.1 < 4.0.1-1 < 4.0.1-2 < 4.0.2-1"

# --- publishing -------------------------------------------------------------------------------
# package REL CORE DAEMON_VERSION PLATFORM DIR [noota]: a CI package harmony-ng-linux-<arch>.tar.gz in DIR
package() {
  _p="$T/pkgsrc/harmony-ng-linux"
  rm -rf "$T/pkgsrc"; mkdir -p "$_p/lib" "$_p/install" "$5"
  fake_daemon "$3" > "$_p/hub_daemon"
  for f in hub_fetch hub_btstack hub_rf; do echo "new $f $1" > "$_p/$f"; done
  cp "$T/hub_ota_verify" "$_p/"
  echo "v$2" > "$_p/CORE_VERSION"
  echo "v$1" > "$_p/RELEASE"
  [ "${6:-}" = noota ] || echo "$4" > "$_p/OTA_PLATFORM"
  echo "new $1" > "$_p/lib/libbearssl.so.0"
  for f in hub_btstack_run.sh safe_reboot.sh harmony_video.py; do echo "new $f $1" > "$_p/install/$f"; done
  cp "$HERE/install/update.sh" "$_p/install/"
  for f in hub_daemon.service hub_btstack.service hub_rf.service harmony_video.service 70-harmony-rf.rules; do echo "new unit $1" > "$_p/install/$f"; done
  tar -czf "$5/harmony-ng-linux-${4#linux-}.tar.gz" -C "$T/pkgsrc" harmony-ng-linux
}
mkdir -p "$T/ui" && echo "new ui" > "$T/ui/index.html" && tar -czf "$T/webui.tar.gz" -C "$T/ui" .
# publish TAG DIST OUT [SECRET]: tools/ota-publish.sh with the test key (or SECRET)
publish() {
  OTA_SIGNING_KEY="${4:-$SECRET}" OTA_SIGN="$T/ota_sign" OTA_PUBKEY="$PUBHEX" \
    sh "$HERE/tools/ota-publish.sh" "$2" "$1" "$3" "$T/webui.tar.gz" > "$T/pub.out" 2>&1
}

package 4.0.1-2 4.0.1 4.0.1 "$PLAT" "$T/d-good"
package 4.0.1-2 4.0.1 4.0.1 linux-noota "$T/d-good" noota
rc=0; publish v4.0.1-2 "$T/d-good" "$T/ota" || rc=$?
[ "$rc" = 0 ] || cat "$T/pub.out"
check '[ "$rc" = 0 ] && [ "$(cat "$T/ota/$PLAT/VERSION")" = 4.0.1-2 ] && [ -f "$T/ota/$PLAT/manifest.json.sig" ] && [ ! -d "$T/ota/linux-noota" ] &&
       grep -q "\"version\":\"4.0.1\",\"release\":\"4.0.1-2\",\"platform\":\"$PLAT\"" "$T/ota/$PLAT/manifest.json" &&
       [ "$("$T/hub_ota_verify" "$T/ota/$PLAT/manifest.json" "$T/ota/$PLAT/manifest.json.sig" "www.tar.gz=$T/ota/$PLAT/www.tar.gz")" = 4.0.1-2 ]' \
  "ota-publish.sh: a signed folder for the package with online updates (release 4.0.1-2), none without"
rc=0; publish v4.0.1-3 "$T/d-good" "$T/ota-x" || rc=$?
check '[ "$rc" != 0 ] && grep -q "is release" "$T/pub.out"' "ota-publish.sh: refuses a package of another release"
rc=0; publish v4.0.1-2 "$T/d-good" "$T/ota-x" "$SECRET2" || rc=$?
check '[ "$rc" != 0 ] && grep -q "not the key of" "$T/pub.out"' "ota-publish.sh: refuses a secret that is not the public key's"
package 4.0.1-2 4.0.1 4.0.1 linux-noota "$T/d-none" noota
rc=0; publish v4.0.1-2 "$T/d-none" "$T/ota-none" || rc=$?
check '[ "$rc" = 0 ] && [ -z "$(ls "$T/ota-none")" ]' "ota-publish.sh: nothing published without online updates, and no error"

# --- check ------------------------------------------------------------------------------------
# shellcheck disable=SC2034 # read by check (eval)
out=$(HARMONY_OTA_SOURCE="file://$T/ota/$PLAT" sh "$H/update.sh" check)
check 'echo "$out" | grep -q "\"remote_version\":\"4.0.1-2\"" && echo "$out" | grep -q "\"update_available\":true"' "check: 4.0.1-2 is offered over 4.0.1-1 (the default source)"
check '[ "$(cat "$H/latest_version")" = 4.0.1-2 ] && [ -f "$H/update_available.flag" ] &&
       grep -q "^release_url=https://github.com/Example-Org/harmony-ng-linux/releases/tag/v4.0.1-2$" "$H/update_state.conf"' \
  "check: latest_version, the flag and the release page written"

apply() { touch "$T/flag"; sh "$H/update.sh" apply "file://$1" > "$T/out" 2>&1; }
state() { sed -n 's/^state=//p' "$T/state" 2>/dev/null; }

# --- refused releases: nothing installed ------------------------------------------------------
# folder NAME: the good release, then changed (a file after signing, another platform, another key)
folder() {
  rm -rf "${T:?}/${1:?}"; cp -R "$T/ota/$PLAT" "$T/$1"
  case "$1" in
    tampered) echo extra >> "$T/$1/www.tar.gz" ;;
    otherplat) sed "s/\"platform\":\"$PLAT\"/\"platform\":\"v4\"/" "$T/ota/$PLAT/manifest.json" > "$T/$1/manifest.json"
               OTA_SIGNING_KEY="$SECRET" "$T/ota_sign" sign "$T/$1/manifest.json" > "$T/$1/manifest.json.sig" ;;
    otherkey) OTA_SIGNING_KEY="$SECRET2" "$T/ota_sign" sign "$T/$1/manifest.json" > "$T/$1/manifest.json.sig" ;;
  esac
}
for c in tampered:"a file changed after signing" otherplat:"a manifest for another platform" otherkey:"another key"; do
  name=${c%%:*}; what=${c#*:}
  folder "$name"
  rc=0; apply "$T/$name" || rc=$?
  check '[ "$rc" != 0 ] && [ "$(state)" = failed ] && [ "$(cat "$H/bin/hub_fetch")" = "old hub_fetch" ] && [ "$(cat "$W/index.html")" = "old ui" ] && [ "$(cat "$H/VERSION")" = 4.0.1-1 ] && [ ! -f "$T/flag" ]' \
    "refused: $what (nothing installed, state=failed, flag removed)"
done

# --- a good release ---------------------------------------------------------------------------
: > "$T/systemctl.log"
rc=0; apply "$T/ota/$PLAT" || rc=$?
[ "$rc" = 0 ] || cat "$T/out"
check '[ "$rc" = 0 ] && [ "$(cat "$H/bin/hub_fetch")" = "new hub_fetch 4.0.1-2" ] && [ "$(cat "$H/VERSION")" = 4.0.1-2 ] && [ "$(cat "$H/RELEASE")" = v4.0.1-2 ]' \
  "apply: release 4.0.1-2 installed and recorded"
check '[ "$(cat "$W/index.html")" = "new ui" ] && [ "$(cat "$H/lib/libbearssl.so.0")" = "new 4.0.1-2" ] && [ "$(cat "$U/hub_daemon.service")" = "new unit 4.0.1-2" ] && [ "$(cat "$H/bin/safe_reboot.sh")" = "new safe_reboot.sh 4.0.1-2" ]' \
  "apply: programs, library, scripts, units and web UI replaced"
check '[ "$(cat "$H/bin/hub_rf")" = "new hub_rf 4.0.1-2" ] && [ "$(cat "$U/hub_rf.service")" = "new unit 4.0.1-2" ] && [ "$(cat "$UD/70-harmony-rf.rules")" = "new unit 4.0.1-2" ] &&
       grep -q "^try-restart hub_rf.service" "$T/systemctl.log"' \
  "apply: hub_rf, its unit and the radio's udev rule installed, hub_rf restarted if it runs"
check '[ "$(cat "$H/bin/harmony_video.py")" = "new harmony_video.py 4.0.1-2" ] && [ "$(cat "$U/harmony_video.service")" = "new unit 4.0.1-2" ]' \
  "apply: harmony_video.py and its unit installed"
check '[ "$(state)" = restarting ] && grep -q "^version=4.0.1-2" "$T/state" && grep -q "^run=run-1" "$T/state" && [ ! -f "$T/flag" ] && [ ! -d "$T/lock" ]' \
  "apply: state restarting 4.0.1-2 with the run id, flag and lock removed"
check '[ "$(cat "$H/.rollback/bin/hub_fetch")" = "old hub_fetch" ] && [ "$(cat "$H/.rollback/www/index.html")" = "old ui" ]' "apply: the old release kept in .rollback"

# --- a release that does not start: rolled back -----------------------------------------------
package 4.0.2-1 4.0.2 "" "$PLAT" "$T/d-broken"
rc=0; publish v4.0.2-1 "$T/d-broken" "$T/ota-broken" || rc=$?
rc=0; apply "$T/ota-broken/$PLAT" || rc=$?
check '[ "$rc" != 0 ] && [ "$(state)" = failed ] && grep -q "rolling back" "$T/out"' "a hub_daemon that does not come up: rolled back, state=failed"
check '[ "$(cat "$H/bin/hub_fetch")" = "new hub_fetch 4.0.1-2" ] && [ "$(cat "$H/VERSION")" = 4.0.1-2 ] && [ "$(cat "$H/RELEASE")" = v4.0.1-2 ] && [ "$(cat "$U/hub_daemon.service")" = "new unit 4.0.1-2" ] && grep -q 4.0.1 "$A/api/system-info"' \
  "rolled back: release 4.0.1-2's files, release and units back, and running"

[ "$fail" = 0 ] && echo "[+] test_update passed" || echo "[-] test_update FAILED"
exit "$fail"
