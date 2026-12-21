#!/bin/sh
# The release's Raspberry Pi image, from its arm64 package, in OUTDIR:
#   harmony-ng-linux-pi-arm64.img.xz  Raspberry Pi OS Lite (64-bit) with harmony-ng (build-image.sh)
#   rpi-imager.json                   a Raspberry Pi Imager repository listing it, with Imager's
#                                     customisation (Wi-Fi, user, hostname) on, as for Raspberry Pi OS
#
#   image/release-image.sh harmony-ng-linux-arm64.tar.gz owner/name v4.0.1-1 OUTDIR
#
# The base image is the one Raspberry Pi's Imager list offers now as "Raspberry Pi OS Lite (64-bit)",
# checked against that list's sha256. The web UI is the core release's, checked against its
# sha256sums.txt. Needs curl, python3, xz, and root (or sudo) for build-image.sh.
set -eu
PKG=${1:?usage: release-image.sh PACKAGE owner/name TAG OUTDIR}
REPO=${2:?usage}
TAG=${3:?usage}
OUT=${4:?usage}
HERE=$(cd "$(dirname "$0")" && pwd)
OS_LIST=${RPI_OS_LIST:-https://downloads.raspberrypi.com/os_list_imagingutility_v4.json}
BASE_NAME=${RPI_BASE_NAME:-Raspberry Pi OS Lite (64-bit)}
CORE_RELEASES=${HARMONY_RELEASES:-https://github.com/Harmony-NG/harmony-ng/releases/download}
IMG=harmony-ng-linux-pi-arm64.img
die() { echo "[-] $*" >&2; exit 1; }
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

# the base image: Raspberry Pi's current entry
curl -fsSL -o "$W/os_list.json" "$OS_LIST" || die "could not download $OS_LIST"
python3 -I - "$W/os_list.json" "$BASE_NAME" > "$W/base.env" <<'EOF'
import json, sys
def walk(items):
    for o in items:
        if "subitems" in o:
            yield from walk(o["subitems"])
        else:
            yield o
name = sys.argv[2]
hit = [o for o in walk(json.load(open(sys.argv[1]))["os_list"]) if o.get("name") == name]
if not hit:
    sys.exit(f"no '{name}' in Raspberry Pi's Imager list")
o = hit[0]
print(f"BASE_URL='{o['url']}'")
print(f"BASE_SHA='{o['extract_sha256']}'")
print(f"BASE_INIT='{o.get('init_format', '')}'")
print(f"BASE_DEVICES='{' '.join(o.get('devices', []))}'")
EOF
. "$W/base.env"
echo "[-] Base: $BASE_URL ($BASE_INIT; $BASE_DEVICES)"
BASE_FILE="$W/$(basename "$BASE_URL")"
curl -fsSL -o "$BASE_FILE" "$BASE_URL" || die "could not download $BASE_URL"

# the web UI of the core release the package was built from
CORE=$(tar -xzOf "$PKG" harmony-ng-linux/CORE_VERSION)
case "$CORE" in v[0-9]*.[0-9]*.[0-9]*) ;; *) die "$PKG: CORE_VERSION '$CORE' is not a core release" ;; esac
WWW=harmony-webui-$CORE.tar.gz
curl -fsSL -o "$W/$WWW" "$CORE_RELEASES/$CORE/$WWW" && curl -fsSL -o "$W/core-sums" "$CORE_RELEASES/$CORE/sha256sums.txt" ||
  die "could not download $WWW from $CORE_RELEASES/$CORE"
(cd "$W" && grep " $WWW\$" core-sums | sha256sum -c - >/dev/null) || die "$WWW does not match core's sha256sums.txt"

SUDO=""; [ "$(id -u)" = 0 ] || SUDO=sudo
$SUDO env BUILD_IMAGE_TRACE="${BUILD_IMAGE_TRACE:-}" sh "$HERE/build-image.sh" --base "$BASE_FILE" --base-sha256 "$BASE_SHA" --package "$PKG" \
  --www "$W/$WWW" --out "$W/$IMG"
$SUDO chown "$(id -u):$(id -g)" "$W/$IMG"
rm -f "$BASE_FILE"
EXTRACT_SIZE=$(wc -c < "$W/$IMG" | tr -d ' ')
EXTRACT_SHA=$(sha256sum "$W/$IMG" | cut -d' ' -f1)
echo "[-] Compressing $IMG"
xz -T0 -6 -c "$W/$IMG" > "$OUT/$IMG.xz"
DL_SIZE=$(wc -c < "$OUT/$IMG.xz" | tr -d ' ')
DL_SHA=$(sha256sum "$OUT/$IMG.xz" | cut -d' ' -f1)

python3 -I - > "$OUT/rpi-imager.json" <<EOF
import json
print(json.dumps({"os_list": [{
    "name": "harmony-ng (Raspberry Pi OS Lite 64-bit)",
    "description": "harmony-ng-linux $TAG (harmony-ng $CORE) on Raspberry Pi OS Lite: activities, IR, Bluetooth and the harmony-ng web UI (port 8089) on a Pi, without a Harmony Hub.",
    "url": "https://github.com/$REPO/releases/download/$TAG/$IMG.xz",
    "extract_size": $EXTRACT_SIZE,
    "extract_sha256": "$EXTRACT_SHA",
    "image_download_size": $DL_SIZE,
    "image_download_sha256": "$DL_SHA",
    "release_date": "$(date -u +%Y-%m-%d)",
    "init_format": "$BASE_INIT",
    "devices": "$BASE_DEVICES".split(),
}]}, indent=2))
EOF
echo "[+] $OUT/$IMG.xz ($DL_SIZE bytes) and rpi-imager.json"
