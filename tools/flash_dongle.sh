#!/bin/sh
# Flash or update the Harmony-NG nRF52840 RF dongle (PCA10059) using Nordic's Open DFU bootloader.
#
# Usage:
#   tools/flash_dongle.sh PATH_TO_DFU_ZIP [PORT]
#
# If the dongle is running Harmony-NG firmware (USB cafe:4012), this script sends 'f\r\n' over its
# CDC console to trigger a software pin reset into DFU mode (USB 1915:521f). Pass DFU_CMD=F if a
# clone's bootloader ignores pin resets. Requires nrfutil (usb-serial DFU).
set -eu

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "usage: $0 PATH_TO_DFU_ZIP [PORT]" >&2
    exit 64
fi

PKG="$1"
PORT="${2:-/dev/ttyACM0}"
DFU_CMD="${DFU_CMD:-f}"

[ -f "$PKG" ] || { echo "error: DFU package not found: $PKG" >&2; exit 1; }
command -v nrfutil >/dev/null 2>&1 || { echo "error: nrfutil not found in PATH" >&2; exit 1; }

in_dfu() {
    for d in /sys/bus/usb/devices/*; do
        [ -f "$d/idVendor" ] && [ -f "$d/idProduct" ] || continue
        if [ "$(cat "$d/idVendor" 2>/dev/null):$(cat "$d/idProduct" 2>/dev/null)" = "1915:521f" ]; then
            return 0
        fi
    done
    return 1
}

if ! in_dfu; then
    [ -c "$PORT" ] || { echo "error: dongle not in DFU and $PORT does not exist" >&2; exit 1; }
    echo "[*] Sending '$DFU_CMD' to $PORT to enter DFU mode..."
    stty -F "$PORT" 115200 raw -echo
    printf '%s\r\n' "$DFU_CMD" > "$PORT"
    i=0
    while [ "$i" -lt 20 ]; do
        sleep 0.5
        if in_dfu && [ -c "$PORT" ]; then
            break
        fi
        i=$((i + 1))
    done
    if ! in_dfu; then
        echo "error: dongle did not enter DFU (1915:521f); try DFU_CMD=F or press the reset button" >&2
        exit 1
    fi
fi

echo "[*] Flashing $PKG via $PORT..."
exec nrfutil dfu usb-serial -pkg "$PKG" -p "$PORT"
