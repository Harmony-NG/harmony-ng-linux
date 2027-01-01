#!/bin/sh
# Install harmony-ng on a Linux system with systemd (Raspberry Pi OS, Debian), from a release
# package (this folder next to the programs) or from ./build.sh's output. Run as root on the board:
#
#   sudo sh install.sh [--from DIR] [--www DIR|harmony-webui-<version>.tar.gz|--no-www] [--no-start]
#   sudo sh install.sh --uninstall
#
#   --from DIR   the programs (default: the folder above this one in a release package, else
#                ../build/output from a checkout)
#   --www PATH   the web UI: harmony-webui-<version>.tar.gz from the harmony-ng release of the
#                same version, or a built folder. Without it the installer downloads that tarball
#                from the core release in CORE_VERSION (checked against its sha256sums.txt).
#   --no-www     leave the web UI in /cache/www as it is (no download)
#   --no-start   install and enable, do not start now
#   --uninstall  stop and remove the services and programs; /data/harmony (settings) stays
#
# Layout as on the Hub, so that every path in hub_daemon holds: programs in /data/harmony/bin,
# BearSSL in /data/harmony/lib, settings in /data/harmony, the web UI in /cache/www (linked from
# /data/harmony/www). BlueZ's bluetoothd is stopped and disabled: hub_btstack takes the HCI adapter itself.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
if [ -f "$HERE/../hub_daemon" ]; then FROM="$HERE/.."; else FROM="$HERE/../build/output"; fi
WWW=""
NO_WWW=0
START=1
UNINSTALL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --from) FROM="$2"; shift 2 ;;
    --www) WWW="$2"; shift 2 ;;
    --no-start) START=0; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --no-www) NO_WWW=1; shift ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (--help)" >&2; exit 2 ;;
  esac
done

[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)." >&2; exit 1; }
command -v systemctl >/dev/null || { echo "systemd not found: this installer needs it." >&2; exit 1; }

UNITS="hub_daemon.service hub_btstack.service"
# hub_rf: only with a USB radio for Harmony RF remotes; the radio's udev rule starts it
RF_UNIT="hub_rf.service"
RF_RULE="/etc/udev/rules.d/70-harmony-rf.rules"
# camera pictures on a screen remote: the user enables it
VIDEO_UNIT="harmony_video.service"

if [ "$UNINSTALL" = 1 ]; then
  for u in $UNITS $RF_UNIT $VIDEO_UNIT; do
    systemctl disable --now "$u" 2>/dev/null || true
    rm -f "/etc/systemd/system/$u"
  done
  rm -f "$RF_RULE"
  udevadm control --reload 2>/dev/null || true
  systemctl daemon-reload
  rm -f /data/harmony/bin/hub_daemon /data/harmony/bin/hub_btstack /data/harmony/bin/hub_fetch /data/harmony/bin/hub_rf \
        /data/harmony/bin/hub_ota_verify /data/harmony/bin/hub_btstack_run.sh /data/harmony/bin/safe_reboot.sh \
        /data/harmony/bin/flash_rf_dongle.sh /data/harmony/bin/setup_failover.sh /data/harmony/bin/harmony_video.py \
        /data/harmony/lib/libbearssl.so.0 /data/harmony/RELEASE /data/harmony/update.sh /data/harmony/VERSION
  rm -rf /data/harmony/.update /data/harmony/.rollback
  echo "Removed. Settings stay in /data/harmony; the web UI in /cache/www."
  [ ! -f /etc/harmony-video.json ] || echo "The cameras' settings and passwords stay in /etc/harmony-video.json."
  echo "To use BlueZ again: systemctl enable --now bluetooth"
  exit 0
fi

for f in hub_daemon hub_btstack hub_fetch lib/libbearssl.so.0; do
  [ -f "$FROM/$f" ] || { echo "$FROM/$f is missing: build with ./build.sh (or --from DIR)." >&2; exit 1; }
done
# a build for another CPU fails here rather than in a restart loop (ELF e_machine against uname -m)
_mach=$(od -An -tu2 -j18 -N2 "$FROM/hub_daemon" | tr -d ' ')
case "$(uname -m)" in
  aarch64|arm64) _want=183 ;;
  armv6l|armv5*) echo "$(uname -m) is not supported: the armhf build needs an ARMv7 CPU or newer." >&2; exit 1 ;;
  armv7l|armv8l|armhf) _want=40 ;;
  x86_64) _want=62 ;;
  *) _want="$_mach" ;;
esac
[ "$_mach" = "$_want" ] || { echo "$FROM/hub_daemon is built for another CPU (ELF machine $_mach, this is $(uname -m))." >&2; exit 1; }

# plugin downloads (plugin_mgr.c) run wget
if ! command -v wget >/dev/null; then
  if command -v apt-get >/dev/null; then
    echo "Installing wget (plugin downloads)..."
    { apt-get install -y wget >/dev/null 2>&1 || { apt-get update >/dev/null && apt-get install -y wget >/dev/null; }; } ||
      echo "warning: wget not installed: plugins cannot be downloaded" >&2
  else
    echo "warning: wget not found: plugins cannot be downloaded" >&2
  fi
fi

# Without --www, the web UI of the core release these programs were built from (CORE_VERSION, a
# tag such as v4.0.1; a build between tags has none). A failed download leaves the web UI as it is.
RELEASES=${HARMONY_RELEASES:-https://github.com/Harmony-NG/harmony-ng/releases/download}
_tmp=""
trap '[ -z "$_tmp" ] || rm -rf "$_tmp"' EXIT
fetch() { # URL FILE
  if command -v wget >/dev/null; then wget -q -O "$2" "$1"
  elif command -v curl >/dev/null; then curl -fsSL -o "$2" "$1"
  else return 1; fi
}
if [ -z "$WWW" ] && [ "$NO_WWW" = 0 ]; then
  _ver=$(cat "$FROM/CORE_VERSION" 2>/dev/null || true)
  case "$_ver" in
    v[0-9]*-g*|*[!0-9A-Za-z.-]*|"")
      echo "note: no core release tag in $FROM/CORE_VERSION ('$_ver'): web UI not downloaded (--www)." ;;
    v[0-9]*)
      _tmp=$(mktemp -d)
      _tgz="harmony-webui-$_ver.tar.gz"
      echo "Downloading the web UI ($_tgz)..."
      if fetch "$RELEASES/$_ver/$_tgz" "$_tmp/$_tgz" && fetch "$RELEASES/$_ver/sha256sums.txt" "$_tmp/sha256sums.txt" &&
         (cd "$_tmp" && grep " $_tgz\$" sha256sums.txt | sha256sum -c - >/dev/null 2>&1); then
        WWW="$_tmp/$_tgz"
      else
        echo "warning: could not download or verify $_tgz from $RELEASES/$_ver: web UI not updated (--www)." >&2
      fi ;;
    *)
      echo "note: no core release tag in $FROM/CORE_VERSION ('$_ver'): web UI not downloaded (--www)." ;;
  esac
fi

for u in $RF_UNIT $UNITS; do systemctl stop "$u" 2>/dev/null || true; done

mkdir -p /data/harmony/bin /data/harmony/lib /data/harmony/config /data/harmony/plugins /cache/www
install -m 755 "$FROM/hub_daemon" "$FROM/hub_btstack" "$FROM/hub_fetch" /data/harmony/bin/
install -m 644 "$FROM/lib/libbearssl.so.0" /data/harmony/lib/
[ -f "$FROM/hub_rf" ] && install -m 755 "$FROM/hub_rf" /data/harmony/bin/
install -m 755 "$HERE/hub_btstack_run.sh" "$HERE/safe_reboot.sh" /data/harmony/bin/
# opt-in helpers: the RF dongle flasher (hub_rf.service also reads the dongle's version with it) and
# the Ethernet/Wi-Fi failover setup (a package from before them has none)
for f in flash_rf_dongle.sh setup_failover.sh; do
  if [ -f "$HERE/$f" ]; then install -m 755 "$HERE/$f" /data/harmony/bin/; fi
done
# online updates from the web UI: hub_daemon runs /data/harmony/update.sh, which checks a release
# with hub_ota_verify (a package from before online updates has none)
install -m 755 "$HERE/update.sh" /data/harmony/update.sh
if [ -f "$FROM/hub_ota_verify" ]; then install -m 755 "$FROM/hub_ota_verify" /data/harmony/bin/; fi
# the harmony-ng-linux release (v4.0.1-1: core's version and this project's release number of it), as
# a release package names it; a build from a checkout has none
if [ -f "$FROM/RELEASE" ]; then
  install -m 644 "$FROM/RELEASE" /data/harmony/RELEASE
else
  rm -f /data/harmony/RELEASE
fi
# the installed version, as update.sh compares it: the release (4.0.1-1), else core's (4.0.1; none
# between core releases)
_ver=$(tr -d ' \t\r\n' 2>/dev/null < "$FROM/RELEASE" || tr -d ' \t\r\n' 2>/dev/null < "$FROM/CORE_VERSION" || true)
_ver=${_ver#v}
case "$_ver" in
  ""|*[!0-9.-]*|*-*-*|*-|-*|*.-*) rm -f /data/harmony/VERSION ;;
  *) echo "$_ver" > /data/harmony/VERSION ;;
esac

if [ -n "$WWW" ]; then
  if [ -d "$WWW" ]; then
    cp -R "$WWW"/. /cache/www/
  elif [ -f "$WWW" ]; then
    tar -xzf "$WWW" -C /cache/www
  else
    echo "--www $WWW: not a folder or a file" >&2; exit 1
  fi
  echo "Web UI installed in /cache/www."
elif [ ! -f /cache/www/index.html ] && [ ! -f /cache/www/index.html.gz ]; then
  echo "note: no web UI (--www): the API answers on port 8089, the page itself is missing."
fi
if [ -d /data/harmony/www ] && [ ! -L /data/harmony/www ]; then
  cp -R /data/harmony/www/. /cache/www/ && rm -rf /data/harmony/www
fi
ln -sfn /cache/www /data/harmony/www

install -m 644 "$HERE/hub_daemon.service" "$HERE/hub_btstack.service" /etc/systemd/system/
if [ -f /data/harmony/bin/hub_rf ]; then
  install -m 644 "$HERE/hub_rf.service" /etc/systemd/system/
  install -m 644 "$HERE/70-harmony-rf.rules" "$RF_RULE"
  # camera pictures on a screen remote (docs/rf-remotes.md); runs once /etc/harmony-video.json is there
  if [ -f "$HERE/harmony_video.py" ]; then
    install -m 755 "$HERE/harmony_video.py" /data/harmony/bin/
    install -m 644 "$HERE/$VIDEO_UNIT" /etc/systemd/system/
  fi
  udevadm control --reload 2>/dev/null || true
fi
systemctl daemon-reload
_rel=$(cat /data/harmony/RELEASE 2>/dev/null || true)
if systemctl is-enabled bluetooth.service >/dev/null 2>&1 || systemctl is-active bluetooth.service >/dev/null 2>&1; then
  echo "Stopping and disabling bluetooth.service (BlueZ): hub_btstack uses the controller itself."
  systemctl disable --now bluetooth.service 2>/dev/null || true
fi
systemctl enable $UNITS >/dev/null 2>&1
if [ "$START" = 1 ]; then
  systemctl start $UNITS
  systemctl try-restart "$VIDEO_UNIT" 2>/dev/null || true
  echo "Started${_rel:+ harmony-ng-linux $_rel}. Web UI and API: http://$(hostname).local:8089/"
  if [ -f "$RF_RULE" ]; then
    # a radio already plugged in: let its rule start hub_rf now
    udevadm trigger --subsystem-match=hidraw --action=add 2>/dev/null || true
  fi
else
  echo "Installed and enabled; starts at the next boot (or: systemctl start $UNITS)."
fi

if ! ls /dev/lirc* >/dev/null 2>&1; then
  cat <<'NOTE'

No /dev/lirc device: IR sends and learning need the kernel's IR drivers. On a Raspberry Pi add to
/boot/firmware/config.txt and reboot (IR LED driver on GPIO18, receiver on GPIO17):
  dtoverlay=pwm-ir-tx,gpio_pin=18
  dtoverlay=gpio-ir,gpio_pin=17
  dtparam=audio=off
NOTE
fi
