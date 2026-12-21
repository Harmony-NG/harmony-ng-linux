#!/bin/sh
# A Raspberry Pi OS Lite image with harmony-ng ready to run, from Raspberry Pi's own image and a
# release package. Flash it with Raspberry Pi Imager, which still asks for Wi-Fi, user and hostname
# (cloud-init, untouched here; harmony-ng-wifi.service makes sure the Wi-Fi network is added). On the first boot harmony-ng-firstboot.service runs the package's
# install.sh offline, and the web UI answers at http://<hostname>.local:8089/.
#
#   sudo image/build-image.sh --base raspios-lite-arm64.img.xz --package harmony-ng-linux-arm64.tar.gz \
#        --www harmony-webui-v4.0.1.tar.gz --out harmony-ng-linux-pi-arm64.img [--base-sha256 SHA]
#
# --base-sha256: the expected sha256 of the decompressed base image (Raspberry Pi's extract_sha256).
# The result is uncompressed; xz it for a release. Needs root (loop devices and mount), xz, sfdisk,
# e2fsck and resize2fs: Linux only.
#
# What changes in the base image:
#   rootfs  /opt/harmony-ng-linux       the release package, and www.tar.gz (the web UI)
#           harmony-ng-firstboot.service, enabled
#           harmony-ng-wifi.service, enabled: Imager's Wi-Fi as a NetworkManager connection
#           (/usr/local/lib/harmony-ng-linux/harmony-ng-wifi.py; cloud-init alone left a Pi 3A+ offline)
#           /etc/hostname               harmony (Imager's hostname replaces it)
#   boot    config.txt                  the IR overlays (IR LED on GPIO18, receiver on GPIO17)
set -eu
[ -z "${BUILD_IMAGE_TRACE:-}" ] || set -x
HERE=$(cd "$(dirname "$0")" && pwd)
BASE="" PKG="" WWW="" OUT="" BASE_SHA=""
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE=$2; shift 2 ;;
    --base-sha256) BASE_SHA=$2; shift 2 ;;
    --package) PKG=$2; shift 2 ;;
    --www) WWW=$2; shift 2 ;;
    --out) OUT=$2; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
die() { echo "[-] $*" >&2; exit 1; }
[ -n "$BASE" ] && [ -n "$PKG" ] && [ -n "$WWW" ] && [ -n "$OUT" ] || die "usage: see the top of $0"
[ "$(id -u)" = 0 ] || die "needs root (loop devices and mount)"
for f in "$BASE" "$PKG" "$WWW"; do [ -f "$f" ] || die "$f: not found"; done
tar -tzf "$PKG" harmony-ng-linux/install/install.sh >/dev/null 2>&1 || die "$PKG: not a harmony-ng-linux package"

MNT=$(mktemp -d)
LOOPS=""
cleanup() {
  for m in "$MNT/boot" "$MNT/root"; do mountpoint -q "$m" 2>/dev/null && umount "$m"; done
  for l in $LOOPS; do losetup -d "$l" 2>/dev/null || true; done
  rm -rf "$MNT"
}
trap cleanup EXIT

echo "[-] Decompressing $BASE"
case "$BASE" in
  *.xz) xz -dc "$BASE" > "$OUT" ;;
  *) cp "$BASE" "$OUT" ;;
esac
if [ -n "$BASE_SHA" ]; then
  [ "$(sha256sum "$OUT" | cut -d' ' -f1)" = "$BASE_SHA" ] || die "the base image does not match --base-sha256"
  echo "[-] Base image checked against its sha256"
fi

# room for the package and the web UI: 256 MiB more at the end, the root partition (2) grown into it
# (Raspberry Pi OS grows it to the whole card on its first boot anyway)
truncate -s +256M "$OUT"
echo ', +' | sfdisk -q -N 2 --no-reread --no-tell-kernel "$OUT"

part() { # N: "start size" of partition N, in bytes
  partx -g -n "$1" -o START,SECTORS "$OUT" | { read -r _s _n && echo $((_s * 512)) $((_n * 512)); }
}
loop() { # N: a loop device on partition N (run as $(loop N): the caller adds it to LOOPS)
  set -- $(part "$1")
  [ -n "${1:-}" ] || die "no such partition in $OUT"
  losetup --find --show --offset "$1" --sizelimit "$2" "$OUT"
}
BOOT=$(loop 1); LOOPS="$BOOT"
ROOT=$(loop 2); LOOPS="$LOOPS $ROOT"
e2fsck -fy "$ROOT" >/dev/null 2>&1 || [ $? -le 1 ] || die "e2fsck $ROOT failed"
resize2fs "$ROOT" >/dev/null 2>&1 || die "resize2fs $ROOT failed"
mkdir -p "$MNT/boot" "$MNT/root"
mount "$ROOT" "$MNT/root"
mount "$BOOT" "$MNT/boot"
R="$MNT/root"
[ -f "$MNT/boot/config.txt" ] && [ -d "$R/etc/systemd/system" ] || die "$BASE does not look like Raspberry Pi OS"

echo "[-] Adding the package and the web UI"
rm -rf "$R/opt/harmony-ng-linux"
mkdir -p "$R/opt"
tar -xzf "$PKG" -C "$R/opt" --no-same-owner
install -m 644 "$WWW" "$R/opt/harmony-ng-linux/www.tar.gz"
chown -R 0:0 "$R/opt/harmony-ng-linux"

mkdir -p "$R/etc/systemd/system/multi-user.target.wants" "$R/usr/local/lib/harmony-ng-linux"
install -m 755 "$HERE/harmony-ng-wifi.py" "$R/usr/local/lib/harmony-ng-linux/"
for u in harmony-ng-firstboot harmony-ng-wifi; do
  install -m 644 "$HERE/$u.service" "$R/etc/systemd/system/"
  ln -sfn "/etc/systemd/system/$u.service" "$R/etc/systemd/system/multi-user.target.wants/$u.service"
done

# a name that says what it is, until Imager's (cloud-init's) replaces it
echo harmony > "$R/etc/hostname"
sed -i 's/^127\.0\.1\.1[[:space:]].*/127.0.1.1\tharmony/' "$R/etc/hosts"

if ! grep -q '^# harmony-ng' "$MNT/boot/config.txt"; then
  cat >> "$MNT/boot/config.txt" <<'EOF'

# harmony-ng: IR LED driver (e.g. a transistor module) on GPIO18, 38 kHz IR receiver on GPIO17.
# GPIO18's PWM is shared with the analog audio output, which is off. Remove these for a USB IR device.
[all]
dtoverlay=pwm-ir-tx,gpio_pin=18
dtoverlay=gpio-ir,gpio_pin=17
dtparam=audio=off
EOF
fi

REL=$(cat "$R/opt/harmony-ng-linux/RELEASE" 2>/dev/null || echo "a build")
printf 'harmony-ng-linux %s\nbase %s\n' "$REL" "$(basename "$BASE")" > "$R/etc/harmony-ng-linux-image"
sync
echo "[+] $OUT: Raspberry Pi OS ($(basename "$BASE")) with harmony-ng-linux $REL"
