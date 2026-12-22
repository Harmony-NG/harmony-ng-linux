#!/usr/bin/env bash
# Auto-detect and flash the Harmony-NG nRF52840 RF dongle firmware.
# Downloads the latest DFU zip from Harmony-NG/harmony-ng-rf-dongle, verifies SHA256,
# enters bootloader mode if running runtime firmware, flashes via nrfutil, and records
# the installed firmware version in /data/harmony/rf_dongle_version.
#
# Usage:
#   sudo ./tools/flash_rf_dongle.sh [--port /dev/ttyACM0] [--version v0.1.1] [--dry-run]
set -euo pipefail

REPO="Harmony-NG/harmony-ng-rf-dongle"
PORT=""
TAG=""
DRY_RUN=0
VERSION_FILE="/data/harmony/rf_dongle_version"
WORK_DIR=""

cleanup() {
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        rm -rf "$WORK_DIR"
    fi
}
trap cleanup EXIT

usage() {
    cat <<EOF
Usage: $0 [--port /dev/ttyACM0] [--version <tag>] [--dry-run]

Options:
  --port <dev>      Serial port for dongle console/DFU (auto-detected if omitted)
  --version <tag>   Specific release tag (default: latest release on $REPO)
  --dry-run         Detect dongle, resolve release URL, and print steps without flashing
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --port)    PORT="${2:-}"; shift 2 ;;
        --version) TAG="${2:-}"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *)         echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
done

find_usb_tty() {
    local target_vid="$1" target_pid="$2"
    for tty in /sys/class/tty/ttyACM*; do
        [[ -e "$tty" ]] || continue
        local dev_path
        dev_path=$(readlink -f "$tty/device/..")
        local vid pid
        vid=$(cat "$dev_path/idVendor" 2>/dev/null || true)
        pid=$(cat "$dev_path/idProduct" 2>/dev/null || true)
        if [[ "$vid" == "$target_vid" && "$pid" == "$target_pid" ]]; then
            echo "/dev/$(basename "$tty")"
            return 0
        fi
    done
    return 1
}

MODE="unknown"
if [[ -z "$PORT" ]]; then
    if PORT=$(find_usb_tty "1915" "521f"); then
        MODE="bootloader"
    elif PORT=$(find_usb_tty "cafe" "4012"); then
        MODE="runtime"
    fi
fi

API_URL="https://api.github.com/repos/${REPO}/releases/latest"
[[ -n "$TAG" ]] && API_URL="https://api.github.com/repos/${REPO}/releases/tags/${TAG}"

echo "[*] Detected dongle: mode=${MODE} port=${PORT:-none}"

if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] Would query: $API_URL"
    echo "[dry-run] Would download *-dfu.zip and sha256sums.txt, verify checksum"
    echo "[dry-run] If mode=runtime, would stop hub_rf, send 'f' to CDC console to enter DFU bootloader"
    echo "[dry-run] Would flash with: nrfutil dfu usb-serial -pkg <dfu.zip> -p <dfu_port>"
    echo "[dry-run] Would write firmware tag to $VERSION_FILE and restart hub_rf"
    exit 0
fi

if [[ "$EUID" -ne 0 ]]; then
    echo "Error: run as root (sudo)." >&2
    exit 1
fi

if ! command -v nrfutil >/dev/null 2>&1; then
    echo "Error: nrfutil not found. Install with: pip install nrfutil==6.1.7 (or Nordic nrfutil with nrf5sdk-tools)." >&2
    exit 1
fi

if [[ -z "$PORT" ]]; then
    echo "Error: No nRF52840 dongle found (expected USB 1915:521f bootloader or cafe:4012 runtime)." >&2
    exit 1
fi

WORK_DIR=$(mktemp -d)
RELEASE_JSON=$(curl -fsSL "$API_URL")
RESOLVED_TAG=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])' <<< "$RELEASE_JSON")
ZIP_URL=$(python3 -c 'import json,sys; a=[x["browser_download_url"] for x in json.load(sys.stdin)["assets"] if x["name"].endswith("-dfu.zip")]; print(a[0] if a else "")' <<< "$RELEASE_JSON")
SUMS_URL=$(python3 -c 'import json,sys; a=[x["browser_download_url"] for x in json.load(sys.stdin)["assets"] if x["name"]=="sha256sums.txt"]; print(a[0] if a else "")' <<< "$RELEASE_JSON")

if [[ -z "$ZIP_URL" ]]; then
    echo "Error: No *-dfu.zip asset found in release ${RESOLVED_TAG}." >&2
    exit 1
fi

ZIP_NAME=$(basename "$ZIP_URL")
echo "[*] Downloading ${ZIP_NAME} (${RESOLVED_TAG})..."
curl -fsSL "$ZIP_URL" -o "$WORK_DIR/$ZIP_NAME"

if [[ -n "$SUMS_URL" ]]; then
    curl -fsSL "$SUMS_URL" -o "$WORK_DIR/sha256sums.txt"
    (cd "$WORK_DIR" && grep " ${ZIP_NAME}$" sha256sums.txt | sha256sum -c -)
fi

systemctl stop hub_rf 2>/dev/null || true

if [[ "$MODE" == "runtime" ]]; then
    echo "[*] Switching dongle on $PORT to DFU bootloader..."
    stty -F "$PORT" 115200 raw -echo
    printf 'f\r\n' > "$PORT" || true
    for _ in $(seq 1 15); do
        sleep 1
        if PORT=$(find_usb_tty "1915" "521f"); then
            MODE="bootloader"
            break
        fi
    done
    if [[ "$MODE" != "bootloader" ]]; then
        echo "Error: Dongle did not enter bootloader mode. Press the side button on the dongle and re-run." >&2
        exit 1
    fi
fi

echo "[*] Flashing ${ZIP_NAME} to ${PORT}..."
nrfutil dfu usb-serial -pkg "$WORK_DIR/$ZIP_NAME" -p "$PORT"

mkdir -p "$(dirname "$VERSION_FILE")"
echo "${RESOLVED_TAG#v}" > "$VERSION_FILE"
echo "[+] Recorded firmware version ${RESOLVED_TAG#v} in $VERSION_FILE"

systemctl start hub_rf 2>/dev/null || true
echo "[+] Done!"
