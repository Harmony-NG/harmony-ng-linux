#!/bin/sh
# harmony-ng-linux's update.sh: online updates from the web UI, as on a Hub. Installed as
# /data/harmony/update.sh; hub_daemon (core's http_api_ota.c) runs it for the update routes:
#
#   update.sh check [SOURCE] [TOKEN]   the published version (writes latest_version,
#                                       update_available.flag, update_state.conf; prints JSON)
#   update.sh apply [SOURCE] [TOKEN]   download, verify, install, restart, roll back on failure
#   update.sh status                   the last check
#   update.sh dev-list | cleanup       no development builds here; nothing to clean
#
# SOURCE is a folder with VERSION, manifest.json, manifest.json.sig (signed: hub_ota_verify, the
# keys built in), harmony-ng-linux.tar.gz (the CI package) and www.tar.gz (the web UI), as a
# release publishes it (tools/ota-publish.sh). Default: this platform's folder of the ota branch of
# the repository the build comes from (hub_ota_verify --source). Nothing is installed that the
# signed manifest does not name, for another platform, or with another SHA-256.
#
# Versions are releases: 4.0.1-2 is this project's release 2 of harmony-ng 4.0.1, newer than
# 4.0.1-1 and older than 4.0.2-1 (hub_daemon compares them the same way: harmony-ng#960).
# /data/harmony/VERSION holds the installed one.
#
# apply runs in a transient systemd unit of its own (systemd-run): it restarts hub_daemon, whose
# service would otherwise stop it with the restart. The new files go in next to the old ones and
# are renamed over them; the old ones are kept in /data/harmony/.rollback. When hub_daemon does
# not report the new version within UPDATE_HEALTH_SECS (90 s) of the restart, the old files go
# back and the services restart again. hub_daemon reads the progress from /tmp/hub_update.state
# (state=running|restarting|failed, run=, version=, since=) and the apply log; this script removes
# /tmp/hub_updating.flag when it ends.
#
# The paths, the API address and the systemd commands can be changed for tests (HARMONY_*).

H=${HARMONY_DIR:-/data/harmony}
WWW=${HARMONY_WWW:-/cache/www}
UNITS_DIR=${HARMONY_UNIT_DIR:-/etc/systemd/system}
UDEV_DIR=${HARMONY_UDEV_DIR:-/etc/udev/rules.d}
UDEVADM=${HARMONY_UDEVADM:-udevadm}
API=${HARMONY_API:-http://127.0.0.1:8089}
SYSTEMCTL=${HARMONY_SYSTEMCTL:-systemctl}
SYSTEMD_RUN=${HARMONY_SYSTEMD_RUN:-systemd-run}
UPDATE_STATE=${HARMONY_UPDATE_STATE:-/tmp/hub_update.state}
UPDATING_FLAG=${HARMONY_UPDATING_FLAG:-/tmp/hub_updating.flag}
APPLY_LOG=${HARMONY_APPLY_LOG:-/tmp/update_apply.log}
LOCK=${HARMONY_UPDATE_LOCK:-/tmp/hub_update.lock}
UPTIME_FILE=${HARMONY_UPTIME_FILE:-/proc/uptime}
HEALTH_SECS=${UPDATE_HEALTH_SECS:-90}
ACTIVITY_WAIT_SECS=${UPDATE_ACTIVITY_WAIT_SECS:-600}

VERIFY="$H/bin/hub_ota_verify"
SERVICES="hub_btstack.service hub_daemon.service"
WORK="$H/.update"
ROLLBACK="$H/.rollback"
PKG=harmony-ng-linux.tar.gz
WEBUI=www.tar.gz
# installed from the package (path in the package, destination, mode)
PKG_FILES="hub_daemon:bin/hub_daemon:755 hub_fetch:bin/hub_fetch:755 hub_btstack:bin/hub_btstack:755
hub_ota_verify:bin/hub_ota_verify:755 lib/libbearssl.so.0:lib/libbearssl.so.0:644
install/hub_btstack_run.sh:bin/hub_btstack_run.sh:755 install/safe_reboot.sh:bin/safe_reboot.sh:755
install/update.sh:update.sh:755"
PKG_UNITS="hub_daemon.service hub_btstack.service"
# installed when the package has them: hub_rf (RF remotes, harmony-ng#953), the release name and the
# opt-in helpers (the RF dongle flasher, the Ethernet/Wi-Fi failover setup, camera pictures)
OPT_FILES="hub_rf:bin/hub_rf:755 RELEASE:RELEASE:644
install/flash_rf_dongle.sh:bin/flash_rf_dongle.sh:755 install/setup_failover.sh:bin/setup_failover.sh:755
install/harmony_video.py:bin/harmony_video.py:755"
RF_UNIT=hub_rf.service
RF_RULE=70-harmony-rf.rules
VIDEO_UNIT=harmony_video.service

CMD=${1:-status}
REPO_ARG=${2:-}
TOKEN=${3:-}
UPDATE_RUN=${HARMONY_UPDATE_RUN:-}
case "$UPDATE_RUN" in *[!0-9A-Za-z-]*) UPDATE_RUN= ;; esac

# --- helpers ---------------------------------------------------------------------------------

now_secs() { cut -d. -f1 "$UPTIME_FILE" 2>/dev/null; }

# state=... for GET /api/update-status, written whole (a temporary file renamed over it)
set_update_state() {
  { echo "state=$1"; [ -z "$2" ] || echo "version=$2"; [ -z "$UPDATE_RUN" ] || echo "run=$UPDATE_RUN"
    _s=$(now_secs); [ -z "$_s" ] || echo "since=$_s"; } > "$UPDATE_STATE.tmp" 2>/dev/null &&
    mv -f "$UPDATE_STATE.tmp" "$UPDATE_STATE" 2>/dev/null || true
}

# The platform this build installs (linux-arm64, linux-armhf, linux-x86_64)
platform() { "$VERIFY" --platform 2>/dev/null; }

# The default source: this platform's folder of the ota branch (the build's own; a test's
# HARMONY_OTA_SOURCE). There are no development or beta builds: every channel gets the releases.
default_repo() {
  if [ -n "${HARMONY_OTA_SOURCE:-}" ]; then echo "$HARMONY_OTA_SOURCE"; else "$VERIFY" --source 2>/dev/null; fi
}

# A source as hub_daemon passes it: http(s):// (file:// for tests) and safe characters only
repo_ok() {
  case "$1" in
    https://*|http://*|file:///*) ;;
    *) return 1 ;;
  esac
  case "$1" in *[!A-Za-z0-9/.:_@~-]*) return 1 ;; esac
  return 0
}

# fetch URL FILE: curl, else wget. The token, when there is one, goes as a header.
fetch() {
  if command -v curl >/dev/null 2>&1; then
    if [ -n "$TOKEN" ]; then curl -fsSL --max-time 300 -H "Authorization: token $TOKEN" -o "$2" "$1"
    else curl -fsSL --max-time 300 -o "$2" "$1"; fi
  elif command -v wget >/dev/null 2>&1; then
    if [ -n "$TOKEN" ]; then wget -q -T 60 --header="Authorization: token $TOKEN" -O "$2" "$1"
    else wget -q -T 60 -O "$2" "$1"; fi
  else
    echo "[-] Neither curl nor wget is installed: cannot download." >&2
    return 1
  fi
}

# A version: digits and dots, and a release number (4.0.1-2), an optional leading v (printed
# without it)
clean_version() {
  _v=$(printf '%s' "$1" | tr -d ' \t\r\n')
  _v=${_v#v}
  _n=${_v#*-}
  [ "$_n" = "$_v" ] && _n="" || _v=${_v%%-*}
  case "$_v" in ""|.*|*.|*..*|*[!0-9.]*) return 1 ;; esac
  case "$_n" in *[!0-9]*) return 1 ;; esac
  [ -z "$_n" ] && [ "${1#*-}" != "$1" ] && return 1   # "4.0.1-": no number
  echo "$_v${_n:+-$_n}"
}

# is_newer A B: A is newer than B, field by field (a missing field is 0), then by release number
# (none is 0: 4.0.1 < 4.0.1-1 < 4.0.1-2 < 4.0.2)
is_newer() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    ra = 0; rb = 0
    if (index(a, "-")) { ra = substr(a, index(a, "-") + 1) + 0; a = substr(a, 1, index(a, "-") - 1) }
    if (index(b, "-")) { rb = substr(b, index(b, "-") + 1) + 0; b = substr(b, 1, index(b, "-") - 1) }
    na = split(a, x, "."); nb = split(b, y, "."); n = na > nb ? na : nb
    for (i = 1; i <= n; i++) { if (x[i] + 0 > y[i] + 0) exit 0; if (x[i] + 0 < y[i] + 0) exit 1 }
    exit (ra > rb) ? 0 : 1 }'
}

local_version() {
  clean_version "$(cat "$H/VERSION" 2>/dev/null)" || echo 0
}

# --- check -----------------------------------------------------------------------------------

do_check() {
  REPO=$(default_repo)
  repo_ok "$REPO_ARG" && REPO="$REPO_ARG"
  LOCAL=$(local_version)
  _tmp="$H/.check.$$"
  if ! fetch "$REPO/VERSION" "$_tmp" 2>/dev/null || ! REMOTE=$(clean_version "$(cat "$_tmp")"); then
    rm -f "$_tmp"
    echo "{\"ok\":false,\"error\":\"Could not fetch the published version from ${REPO}\"}"
    return 1
  fi
  rm -f "$_tmp"
  echo "$REMOTE" > "$H/latest_version"
  AVAILABLE=0
  if is_newer "$REMOTE" "$LOCAL"; then
    AVAILABLE=1
    touch "$H/update_available.flag"
  else
    rm -f "$H/update_available.flag"
  fi
  cat > "$H/update_state.conf" <<EOF
checkedAt=$(date +%s)
available=${AVAILABLE}
local_version=${LOCAL}
remote_version=${REMOTE}
source=${REPO}
channel=$(tr -d ' \t\r\n' 2>/dev/null < "$H/update_channel" || echo stable)
ota_installable=1
release_url=$("$VERIFY" --releases 2>/dev/null)/tag/v${REMOTE}
next_major=
EOF
  echo "{\"ok\":true,\"local_version\":\"${LOCAL}\",\"remote_version\":\"${REMOTE}\",\"update_available\":$([ "$AVAILABLE" = 1 ] && echo true || echo false),\"ota_installable\":true}"
  return 0
}

# --- apply -----------------------------------------------------------------------------------

# Wait until no activity switch runs, nothing is queued and no steps are left to send (twice,
# 1 s apart): the restart must not cut a switch in the middle. At most ACTIVITY_WAIT_SECS; a
# hub_daemon that does not answer for 60 s does not hold the restart.
wait_activity_switch() {
  _waited=0; _idle=0; _fail=0; _said=0
  while [ "$_waited" -lt "$ACTIVITY_WAIT_SECS" ]; do
    if _st=$(curl -fs --max-time 3 "$API/api/activity" 2>/dev/null || wget -q -T 3 -O - "$API/api/activity" 2>/dev/null); then
      _fail=0
      if ! echo "$_st" | grep -q '"busy":[[:space:]]*true' && ! echo "$_st" | grep -q '"sending":[[:space:]]*true' &&
         ! echo "$_st" | grep -q '"queued":[[:space:]]*"'; then
        _idle=$((_idle + 1))
        if [ "$_idle" -ge 2 ]; then
          [ "$_said" = 0 ] || echo "[+] The activity switch has finished."
          return 0
        fi
        sleep 1; _waited=$((_waited + 1)); continue
      fi
      _idle=0
      [ "$_said" = 1 ] || { echo "[*] An activity switch is running: the restart waits for it (at most ${ACTIVITY_WAIT_SECS} s)."; _said=1; }
    else
      _idle=0; _fail=$((_fail + 2))
      [ "$_fail" -lt 60 ] || { echo "[!] hub_daemon has not answered for 60 s: restarting anyway."; return 0; }
    fi
    sleep 2; _waited=$((_waited + 2))
  done
  echo "[!] The activity switch still runs after ${ACTIVITY_WAIT_SECS} s: restarting anyway."
}

# The version hub_daemon reports (GET /api/system-info, loopback: no login), "" when it does not answer
running_version() {
  _si=$(curl -fs --max-time 3 "$API/api/system-info" 2>/dev/null || wget -q -T 3 -O - "$API/api/system-info" 2>/dev/null) || return 0
  echo "$_si" | sed -n 's/.*"version":[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1
}

# Wait for hub_daemon to answer with version $1 (any version when $1 is empty): 0 when it does
# within HEALTH_SECS
healthy() {
  _t=0
  while [ "$_t" -lt "$HEALTH_SECS" ]; do
    sleep 2; _t=$((_t + 2))
    _rv=$(running_version)
    [ -n "$_rv" ] && { [ -z "$1" ] || [ "$_rv" = "$1" ]; } && return 0
  done
  return 1
}

restart_services() {
  "$SYSTEMCTL" daemon-reload 2>/dev/null
  "$SYSTEMCTL" restart $SERVICES
  # hub_rf runs while its USB radio is plugged in (the udev rule): restarted only when it runs
  "$SYSTEMCTL" try-restart "$RF_UNIT" 2>/dev/null || true
  "$SYSTEMCTL" try-restart "$VIDEO_UNIT" 2>/dev/null || true
}

# install_one SRC DEST MODE: copied next to DEST and renamed over it, so DEST is always whole
install_one() {
  mkdir -p "$(dirname "$2")" && cp -f "$1" "$2.new" && chmod "$3" "$2.new" && mv -f "$2.new" "$2"
}

# Keep the installed files (the rollback), then install the package's
swap_in() {
  rm -rf "$ROLLBACK" && mkdir -p "$ROLLBACK/units" || return 1
  for _e in $PKG_FILES; do
    _dst=$(echo "$_e" | cut -d: -f2)
    if [ -f "$H/$_dst" ]; then mkdir -p "$ROLLBACK/$(dirname "$_dst")" && cp -pf "$H/$_dst" "$ROLLBACK/$_dst" || return 1; fi
  done
  for _e in $OPT_FILES; do
    _dst=$(echo "$_e" | cut -d: -f2)
    if [ -f "$H/$_dst" ]; then mkdir -p "$ROLLBACK/$(dirname "$_dst")" && cp -pf "$H/$_dst" "$ROLLBACK/$_dst" || return 1; fi
  done
  for _u in $PKG_UNITS $RF_UNIT $VIDEO_UNIT; do [ ! -f "$UNITS_DIR/$_u" ] || cp -pf "$UNITS_DIR/$_u" "$ROLLBACK/units/" || return 1; done
  [ ! -f "$UDEV_DIR/$RF_RULE" ] || cp -pf "$UDEV_DIR/$RF_RULE" "$ROLLBACK/units/" || return 1
  [ ! -f "$H/VERSION" ] || cp -pf "$H/VERSION" "$ROLLBACK/VERSION"
  [ ! -d "$WWW" ] || cp -a "$WWW" "$ROLLBACK/www" || return 1

  for _e in $PKG_FILES; do
    _src=$(echo "$_e" | cut -d: -f1); _dst=$(echo "$_e" | cut -d: -f2); _mode=$(echo "$_e" | cut -d: -f3)
    install_one "$WORK/pkg/$_src" "$H/$_dst" "$_mode" || { echo "[-] Could not install $H/$_dst."; return 1; }
  done
  for _u in $PKG_UNITS; do
    install_one "$WORK/pkg/install/$_u" "$UNITS_DIR/$_u" 644 || { echo "[-] Could not install $UNITS_DIR/$_u."; return 1; }
  done
  for _e in $OPT_FILES; do
    _src=$(echo "$_e" | cut -d: -f1); _dst=$(echo "$_e" | cut -d: -f2); _mode=$(echo "$_e" | cut -d: -f3)
    [ ! -f "$WORK/pkg/$_src" ] || install_one "$WORK/pkg/$_src" "$H/$_dst" "$_mode" || { echo "[-] Could not install $H/$_dst."; return 1; }
  done
  # RF remotes: the unit and the radio's udev rule, as install.sh installs them with hub_rf
  if [ -f "$WORK/pkg/hub_rf" ] && [ -f "$WORK/pkg/install/$RF_UNIT" ] && [ -f "$WORK/pkg/install/$RF_RULE" ]; then
    install_one "$WORK/pkg/install/$RF_UNIT" "$UNITS_DIR/$RF_UNIT" 644 &&
      install_one "$WORK/pkg/install/$RF_RULE" "$UDEV_DIR/$RF_RULE" 644 || { echo "[-] Could not install hub_rf's unit and rule."; return 1; }
    "$UDEVADM" control --reload 2>/dev/null || true
  fi
  [ ! -f "$WORK/pkg/install/$VIDEO_UNIT" ] || install_one "$WORK/pkg/install/$VIDEO_UNIT" "$UNITS_DIR/$VIDEO_UNIT" 644 ||
    { echo "[-] Could not install $UNITS_DIR/$VIDEO_UNIT."; return 1; }
  # the web UI: a new folder next to the old one, then swapped
  rm -rf "$WWW.new" "$WWW.old" && mkdir -p "$WWW.new" && tar -xzf "$WORK/$WEBUI" -C "$WWW.new" || {
    echo "[-] Could not unpack the web UI."; rm -rf "$WWW.new"; return 1; }
  if [ -d "$WWW" ]; then mv "$WWW" "$WWW.old" || return 1; fi
  mv "$WWW.new" "$WWW" || { [ ! -d "$WWW.old" ] || mv "$WWW.old" "$WWW"; return 1; }
  rm -rf "$WWW.old"
  echo "$VERSION" > "$H/VERSION.new" && mv -f "$H/VERSION.new" "$H/VERSION"
}

# Put the kept files back
roll_back() {
  echo "[*] Restoring v$(cat "$ROLLBACK/VERSION" 2>/dev/null || echo "?")..."
  for _e in $PKG_FILES; do
    _dst=$(echo "$_e" | cut -d: -f2)
    [ ! -f "$ROLLBACK/$_dst" ] || install_one "$ROLLBACK/$_dst" "$H/$_dst" "$(echo "$_e" | cut -d: -f3)"
  done
  for _e in $OPT_FILES; do
    _dst=$(echo "$_e" | cut -d: -f2)
    [ ! -f "$ROLLBACK/$_dst" ] || install_one "$ROLLBACK/$_dst" "$H/$_dst" "$(echo "$_e" | cut -d: -f3)"
  done
  for _u in $PKG_UNITS $RF_UNIT $VIDEO_UNIT; do [ ! -f "$ROLLBACK/units/$_u" ] || install_one "$ROLLBACK/units/$_u" "$UNITS_DIR/$_u" 644; done
  [ ! -f "$ROLLBACK/units/$RF_RULE" ] || install_one "$ROLLBACK/units/$RF_RULE" "$UDEV_DIR/$RF_RULE" 644
  if [ -d "$ROLLBACK/www" ]; then
    rm -rf "$WWW.old"; [ ! -d "$WWW" ] || mv "$WWW" "$WWW.old"; cp -a "$ROLLBACK/www" "$WWW" && rm -rf "$WWW.old"
  fi
  [ ! -f "$ROLLBACK/VERSION" ] || install_one "$ROLLBACK/VERSION" "$H/VERSION" 644
}

fail() {
  echo "[-] $1"
  set_update_state failed
  return 1
}

do_apply() {
  set_update_state running
  REPO=$(default_repo)
  repo_ok "$REPO_ARG" && REPO="$REPO_ARG"
  [ -x "$VERIFY" ] || { fail "$VERIFY is missing: cannot check the release signature."; return 1; }
  echo "[*] Update source: $REPO ($(platform))"
  rm -rf "$WORK" && mkdir -p "$WORK/pkg" || { fail "Cannot create $WORK."; return 1; }

  fetch "$REPO/manifest.json" "$WORK/manifest.json" && fetch "$REPO/manifest.json.sig" "$WORK/manifest.json.sig" ||
    { fail "Could not download the release manifest from $REPO."; return 1; }
  VERSION=$("$VERIFY" "$WORK/manifest.json" "$WORK/manifest.json.sig" 2>&1) ||
    { fail "The release manifest is refused: $VERSION"; return 1; }
  VERSION=$(clean_version "$VERSION") || { fail "The release manifest has no valid version."; return 1; }
  echo "[*] Signed release v$VERSION (installed: v$(local_version))."

  echo "[*] Downloading..."
  fetch "$REPO/$PKG" "$WORK/$PKG" && fetch "$REPO/$WEBUI" "$WORK/$WEBUI" ||
    { fail "Could not download the release files from $REPO."; return 1; }
  _why=$("$VERIFY" "$WORK/manifest.json" "$WORK/manifest.json.sig" "$PKG=$WORK/$PKG" "$WEBUI=$WORK/$WEBUI" 2>&1) ||
    { fail "The downloaded files do not match the signed manifest: $_why"; return 1; }
  tar -xzf "$WORK/$PKG" -C "$WORK/pkg" --strip-components=1 || { fail "Could not unpack $PKG."; return 1; }
  for _e in $PKG_FILES; do
    _src=$(echo "$_e" | cut -d: -f1)
    [ -f "$WORK/pkg/$_src" ] || { fail "The package has no $_src."; return 1; }
  done
  for _u in $PKG_UNITS; do [ -f "$WORK/pkg/install/$_u" ] || { fail "The package has no install/$_u."; return 1; }; done
  # the version the new hub_daemon reports: core's release (CORE_VERSION; none between releases)
  EXPECT=$(clean_version "$(cat "$WORK/pkg/CORE_VERSION" 2>/dev/null)") || EXPECT=""
  echo "[+] Verified."

  wait_activity_switch
  echo "[*] Installing v$VERSION..."
  if ! swap_in; then
    roll_back
    restart_services
    fail "The installation failed: v$(local_version) is back."
    return 1
  fi
  set_update_state restarting "$VERSION"
  echo "[*] Restarting the services..."
  restart_services
  if healthy "$EXPECT"; then
    echo "[+] v$VERSION is running."
    rm -rf "$WORK"
    return 0
  fi
  echo "[-] hub_daemon did not answer${EXPECT:+ with v$EXPECT} within ${HEALTH_SECS} s: rolling back."
  roll_back
  restart_services
  rm -rf "$WORK"
  fail "The update to v$VERSION did not start: v$(local_version) is back."
  return 1
}

apply_locked() {
  # one apply at a time; a lock left by a run that died is taken over
  if ! mkdir "$LOCK" 2>/dev/null; then
    _pid=$(cat "$LOCK/pid" 2>/dev/null)
    if [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
      echo "[-] A software update is already running."
      return 1
    fi
    rm -rf "$LOCK"; mkdir "$LOCK" 2>/dev/null || { echo "[-] A software update is starting."; return 1; }
  fi
  echo $$ > "$LOCK/pid"
  trap 'rm -rf "$LOCK"; rm -f "$UPDATING_FLAG"' EXIT
  do_apply
}

# --- main ------------------------------------------------------------------------------------

case "$CMD" in
  check)
    do_check
    ;;
  apply)
    # Out of hub_daemon's service first: restarting hub_daemon stops every process of its service.
    # The output goes on to the apply log hub_daemon reads.
    if [ -z "${HARMONY_UPDATE_DETACHED:-}" ] && command -v "$SYSTEMD_RUN" >/dev/null 2>&1; then
      _unit="harmony-update-$(date +%s)-$$"
      if "$SYSTEMD_RUN" --quiet --collect --unit="$_unit" \
           -p "StandardOutput=append:$APPLY_LOG" -p "StandardError=append:$APPLY_LOG" \
           --setenv=HARMONY_UPDATE_DETACHED=1 --setenv=HARMONY_UPDATE_RUN="$UPDATE_RUN" \
           /bin/sh "$0" apply "$REPO_ARG" "$TOKEN"; then
        exit 0
      fi
      echo "[!] systemd-run failed: updating from here (the restart may cut this log short)."
    fi
    apply_locked
    ;;
  status)
    if [ -f "$H/update_state.conf" ]; then cat "$H/update_state.conf"; else echo "No update check performed yet."; fi
    ;;
  dev-list)
    echo "[-] No development builds for harmony-ng-linux."
    exit 1
    ;;
  cleanup)
    ;;
  *)
    echo "usage: $0 check|apply [SOURCE] [TOKEN] | status" >&2
    exit 2
    ;;
esac
