#!/usr/bin/env bash
# Flash the Harmony-NG nRF52840 RF dongle firmware (Harmony-NG/harmony-ng-rf-dongle).
# Downloads the release's DFU zip, checks it against the release's sha256sums.txt, switches a
# dongle that runs the firmware to its DFU bootloader, flashes it with nrfutil, and records the
# version the dongle then reports (console command `v`) in /data/harmony/rf_dongle_version.
#
# install.sh installs it as /data/harmony/bin/flash_rf_dongle.sh. Usage:
#   sudo /data/harmony/bin/flash_rf_dongle.sh [--port /dev/ttyACMn] [--version <tag>] [--dry-run]
#   sudo /data/harmony/bin/flash_rf_dongle.sh --record-version [--port /dev/ttyACMn]
#
# --record-version only asks the running dongle for its version and writes the file;
# hub_rf.service runs it before hub_rf starts, so the file follows a dongle flashed by hand or
# replaced.
set -euo pipefail

REPO="Harmony-NG/harmony-ng-rf-dongle"
PORT=""
TAG=""
DRY_RUN=0
RECORD_ONLY=0
VERSION_FILE="${RF_DONGLE_VERSION_FILE:-/data/harmony/rf_dongle_version}"
WORK_DIR=""
RF_STOPPED=0
# USB IDs: the Nordic Open DFU bootloader and the harmony-ng-rf-dongle firmware
BOOT_ID="1915:521f"
RUN_ID="cafe:4012"

cleanup() {
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        rm -rf "$WORK_DIR"
    fi
    # hub_rf was stopped for the flash: start it again also when a step failed
    if [[ "$RF_STOPPED" -eq 1 ]]; then
        systemctl start hub_rf 2>/dev/null || true
    fi
}
trap cleanup EXIT

usage() {
    cat <<EOF
Usage: $0 [--port /dev/ttyACMn] [--version <tag>] [--dry-run]
       $0 --record-version [--port /dev/ttyACMn]

Options:
  --port <dev>        the dongle's serial port (console or DFU; found by USB ID if omitted)
  --version <tag>     a release tag (default: the latest release of $REPO)
  --dry-run           find the dongle and print the steps, flash nothing
  --record-version    only read the running firmware's version into $VERSION_FILE
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --port)           PORT="${2:-}"; shift 2 ;;
        --version)        TAG="${2:-}"; shift 2 ;;
        --dry-run)        DRY_RUN=1; shift ;;
        --record-version) RECORD_ONLY=1; shift ;;
        -h|--help)        usage; exit 0 ;;
        *)                echo "Unknown option: $1" >&2; usage; exit 1 ;;
    esac
done

# vid:pid of the USB device behind a tty (/dev/ttyACM0 or ttyACM0), "" when unknown
tty_usb_id() {
    local dev_path vid pid
    dev_path=$(readlink -f "/sys/class/tty/$(basename "$1")/device/..") || return 0
    vid=$(cat "$dev_path/idVendor" 2>/dev/null || true)
    pid=$(cat "$dev_path/idProduct" 2>/dev/null || true)
    if [[ -n "$vid" && -n "$pid" ]]; then echo "$vid:$pid"; fi
    return 0
}

# the first ttyACM of a USB ID
find_usb_tty() {
    local tty
    for tty in /sys/class/tty/ttyACM*; do
        [[ -e "$tty" ]] || continue
        if [[ "$(tty_usb_id "$tty")" == "$1" ]]; then
            echo "/dev/$(basename "$tty")"
            return 0
        fi
    done
    return 1
}

mode_of() {
    case "$(tty_usb_id "$1")" in
        "$BOOT_ID") echo bootloader ;;
        "$RUN_ID")  echo runtime ;;
        *)          echo unknown ;;
    esac
}

# The version the running firmware reports: "harmony-ng-rf-dongle <version>[ (debug commands)]"
# on the console's `v`. Prints <version> without a leading v; fails when there is no answer.
read_fw_version() {
    local port="$1" line ver="" end
    stty -F "$port" 115200 raw -echo 2>/dev/null || return 1
    exec 3<>"$port" || return 1
    printf 'v\r\n' >&3
    end=$((SECONDS + 3))
    while [[ $SECONDS -lt $end ]]; do
        IFS= read -r -t 1 line <&3 || continue
        line=${line%$'\r'}
        if [[ "$line" =~ harmony-ng-rf-dongle\ ([^ ]+) ]]; then
            ver=${BASH_REMATCH[1]}
            break
        fi
    done
    exec 3>&-
    [[ -n "$ver" ]] || return 1
    echo "${ver#v}"
}

record_version() {
    local ver
    if ! ver=$(read_fw_version "$1"); then
        echo "[-] The dongle on $1 did not report its version; $VERSION_FILE left as it is." >&2
        return 1
    fi
    mkdir -p "$(dirname "$VERSION_FILE")"
    echo "$ver" > "$VERSION_FILE"
    echo "[+] Dongle firmware $ver recorded in $VERSION_FILE"
}

if [[ "$RECORD_ONLY" -eq 1 ]]; then
    if [[ -z "$PORT" ]]; then
        # the console can enumerate a moment after the HID node that starts hub_rf
        for _ in 1 2 3 4 5 6; do
            PORT=$(find_usb_tty "$RUN_ID") && break
            PORT=""
            sleep 0.5
        done
    fi
    [[ -n "$PORT" ]] || { echo "[-] No dongle running the firmware ($RUN_ID) found." >&2; exit 1; }
    record_version "$PORT"
    exit $?
fi

MODE="unknown"
if [[ -n "$PORT" ]]; then
    MODE=$(mode_of "$PORT")
elif PORT=$(find_usb_tty "$BOOT_ID"); then
    MODE="bootloader"
elif PORT=$(find_usb_tty "$RUN_ID"); then
    MODE="runtime"
else
    PORT=""
fi

API_URL="https://api.github.com/repos/${REPO}/releases/latest"
[[ -n "$TAG" ]] && API_URL="https://api.github.com/repos/${REPO}/releases/tags/${TAG}"

echo "[*] Detected dongle: mode=${MODE} port=${PORT:-none}"

if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] Would query: $API_URL"
    echo "[dry-run] Would download *-dfu.zip and sha256sums.txt, verify checksum (refused without one)"
    echo "[dry-run] If mode=runtime, would stop hub_rf, send 'f' (then 'F') to CDC console to enter DFU bootloader"
    echo "[dry-run] Would flash with: nrfutil dfu usb-serial -pkg <dfu.zip> -p <dfu_port>"
    echo "[dry-run] Would record the version the dongle reports in $VERSION_FILE and restart hub_rf"
    exit 0
fi

if [[ "$EUID" -ne 0 ]]; then
    echo "Error: run as root (sudo)." >&2
    exit 1
fi

missing=""
for c in curl python3 sha256sum stty; do command -v "$c" >/dev/null 2>&1 || missing="$missing $c"; done
if [[ -n "$missing" ]]; then
    echo "Error: needs$missing (sudo apt install curl python3 coreutils)." >&2
    exit 1
fi
if ! command -v nrfutil >/dev/null 2>&1; then
    cat >&2 <<EOF
Error: nrfutil not found. nrfutil 6.1.7 needs Python 3.9, and Debian 12/13 refuse a system-wide
pip install. Either:
  uv tool install --python 3.9 nrfutil==6.1.7     (uv: https://docs.astral.sh/uv/)
or Nordic's current nrfutil with its nrf5sdk-tools command:
  https://www.nordicsemi.com/Products/Development-tools/nRF-Util
and make sure nrfutil is on root's PATH (sudo env PATH="\$PATH" $0 ...).
EOF
    exit 1
fi

if [[ -z "$PORT" ]]; then
    echo "Error: No nRF52840 dongle found (expected USB $BOOT_ID bootloader or $RUN_ID firmware)." >&2
    exit 1
fi
if [[ "$MODE" == "unknown" ]]; then
    echo "Error: $PORT is neither the dongle's bootloader ($BOOT_ID) nor its firmware ($RUN_ID)." >&2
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
if [[ -z "$SUMS_URL" ]]; then
    echo "Error: release ${RESOLVED_TAG} has no sha256sums.txt: not flashing an unchecked package." >&2
    exit 1
fi

ZIP_NAME=$(basename "$ZIP_URL")
echo "[*] Downloading ${ZIP_NAME} (${RESOLVED_TAG})..."
curl -fsSL "$ZIP_URL" -o "$WORK_DIR/$ZIP_NAME"
curl -fsSL "$SUMS_URL" -o "$WORK_DIR/sha256sums.txt"
SUM_LINE=$(grep -E " \*?${ZIP_NAME//./\\.}\$" "$WORK_DIR/sha256sums.txt" || true)
if [[ -z "$SUM_LINE" ]]; then
    echo "Error: sha256sums.txt of ${RESOLVED_TAG} has no line for ${ZIP_NAME}." >&2
    exit 1
fi
(cd "$WORK_DIR" && sha256sum -c - <<< "$SUM_LINE")

if systemctl is-active --quiet hub_rf 2>/dev/null; then
    systemctl stop hub_rf
    RF_STOPPED=1
fi

if [[ "$MODE" == "runtime" ]]; then
    echo "[*] Switching dongle on $PORT to DFU bootloader..."
    # f resets into the bootloader. A clone whose bootloader ignores that reset comes back with its
    # firmware: F then clears the application, so the bootloader stays until the flash
    for DFU_CMD in f F; do
        [[ "$DFU_CMD" == f ]] || PORT=$(find_usb_tty "$RUN_ID") || break
        stty -F "$PORT" 115200 raw -echo
        printf '%s\r\n' "$DFU_CMD" > "$PORT" || true
        for _ in $(seq 1 10); do
            sleep 1
            if PORT=$(find_usb_tty "$BOOT_ID"); then
                MODE="bootloader"
                break 2
            fi
        done
    done
    if [[ "$MODE" != "bootloader" ]]; then
        echo "Error: Dongle did not enter bootloader mode. Press the side button on the dongle and re-run." >&2
        exit 1
    fi
fi

echo "[*] Flashing ${ZIP_NAME} to ${PORT}..."
nrfutil dfu usb-serial -pkg "$WORK_DIR/$ZIP_NAME" -p "$PORT"

# the new firmware's console, then the version it reports
RUN_PORT=""
for _ in $(seq 1 15); do
    sleep 1
    RUN_PORT=$(find_usb_tty "$RUN_ID") && break
    RUN_PORT=""
done
if [[ -z "$RUN_PORT" ]] || ! record_version "$RUN_PORT"; then
    echo "[-] Flashed ${RESOLVED_TAG}, but the dongle did not come back with its version." >&2
    exit 1
fi
echo "[+] Done!"
