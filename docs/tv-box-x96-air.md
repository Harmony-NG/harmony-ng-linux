# TV box install: X96 Air P3 (Amlogic S905X3)

This guide documents a full, verified installation of **harmony-ng-linux** on an **X96 Air P3**
TV box, based on community report [Harmony-NG/harmony-ng-linux#1](https://github.com/Harmony-NG/harmony-ng-linux/issues/1).

## Operating system

- Image: Debian Trixie from [devmfc/debian-on-amlogic](https://github.com/devmfc/debian-on-amlogic)
- Verified release: [`v6.18.64`](https://github.com/devmfc/debian-on-amlogic/releases/tag/v6.18.64)

## Install (prebuilt release)

For most users, no compiler or git checkout is needed:

```sh
curl -fsSL https://github.com/Harmony-NG/harmony-ng-linux/releases/latest/download/get.sh | sudo sh
```

`get.sh` selects the package for the CPU architecture (`arm64` on S905X3), verifies `sha256sums.txt`,
downloads the matching web UI, and installs the systemd units. Your settings in `/data/harmony`
are preserved across updates.

## Build from source (prerequisites)

If you build `harmony-ng-linux` directly on the box, install the required packages first:

```sh
sudo apt update
sudo apt install build-essential git gcc libc6-dev file
```

Then run `./build.sh` and `sudo ./install/install.sh` as described in [Building](building.md).

## Built-in IR receiver (`meson-ir`)

The X96 Air P3 includes a built-in IR receiver exposed by the `meson-ir` kernel driver as
`/dev/lirc0`. It **receives** raw IR timings (learning works out of the box) and **cannot send**:

```sh
ls -l /dev/lirc*
sudo apt install v4l-utils
ir-ctl -f -d /dev/lirc0
journalctl -u hub_daemon | grep "IR (LIRC)"
```

Expected output includes:

- `Device can receive raw IR`
- `Device cannot send`
- `IR (LIRC): no transmitter found (no /dev/lirc device that can send; set HARMONY_LIRC_TX), receiver /dev/lirc0`

To add IR transmission, plug in a USB IR transceiver supported by the kernel's `mceusb` driver.

## Bluetooth (internal or USB CSR8510 dongle)

For PlayStation cold-boot wake (`ps5-wake`), a **CSR8510** USB Bluetooth dongle (e.g. TP-Link UB400,
USB ID `0a12:0001`) works when selected instead of the internal adapter:

```sh
ls /sys/class/bluetooth
echo hci1 | sudo tee /data/harmony/bt_hci_dev.conf
sudo systemctl restart hub_btstack
```

See [Other boards](other-boards.md#bluetooth-adapter) for details.

## RF remotes (nRF52840 USB dongle)

Use an nRF52840 USB dongle flashed with `harmony-ng-rf-dongle` firmware. You can flash or update it
automatically with:

```sh
sudo ./tools/flash_rf_dongle.sh
```

See [RF remotes](rf-remotes.md).

## Ethernet / Wi-Fi auto-failover (same static IP)

If your TV box has both Ethernet and Wi-Fi and you want automatic failover keeping the same static
IP (matching Harmony Hub behavior), run the opt-in NetworkManager setup helper:

```sh
sudo ./tools/setup_failover.sh --eth eth0 --wifi wlan0 --ip 192.168.1.50/24 --gw 192.168.1.1 --dry-run
```

Remove `--dry-run` to apply.

## After install

- Web UI: `http://<hostname>.local:8089/`
- Logs: `journalctl -u hub_daemon -u hub_btstack -u hub_rf`
