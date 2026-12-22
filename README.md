# harmony-ng-linux

Run [harmony-ng](https://github.com/Harmony-NG/harmony-ng) on a Linux system with systemd instead of a
Logitech Harmony Hub: a Raspberry Pi with Raspberry Pi OS or Debian (64-bit, or 32-bit on an ARMv7
CPU or newer), or any Linux host whose kernel drives an IR LED and receiver. Activities, devices, IR,
Bluetooth, plugins, MQTT, Home Assistant and the web UI are harmony-ng's own.

## Features

- **IR:** an IR LED and receiver on a Raspberry Pi's GPIO pins ([Raspberry Pi](docs/raspberry-pi.md#ir-wiring)),
  or any IR device with a kernel LIRC driver: USB transceivers, a TV box's own receiver
  ([other boards](docs/other-boards.md#ir-without-gpio-usb-and-built-in-receivers)).
- **Bluetooth:** remotes and Bluetooth HID output, on the board's own controller or a USB adapter
  ([other boards](docs/other-boards.md#bluetooth-adapter)).
- **Harmony RF remotes** (Harmony Elite, Companion) through an nRF52840 USB dongle in place of the
  Hub's CC2544 radio ([RF remotes](docs/rf-remotes.md)). Arrives with the next harmony-ng release.
- **Plugins** from the plugin store's `linux-arm64`, `linux-armhf` and `linux-x86_64` builds. In
  progress: an **HDMI-CEC** plugin that uses a Pi's HDMI port to control and read the power, volume
  and input of the TV, receiver and players
  ([harmony-ng-plugins#74](https://github.com/Harmony-NG/harmony-ng-plugins/pull/74)).
- **A ready Raspberry Pi image** for Raspberry Pi Imager, and a 3D-printable
  [Pi 3A+ case](3d-prints/).

## Quick start

**Raspberry Pi (3, 4, 5, Zero 2 W):** in [Raspberry Pi Imager](https://www.raspberrypi.com/software/),
open App Options and set the Content Repository to

```
https://github.com/Harmony-NG/harmony-ng-linux/releases/latest/download/rpi-imager.json
```

choose "harmony-ng" as the operating system, and enter the Wi-Fi network, user and hostname as usual.
After the first boot the web UI is at `http://<hostname>.local:8089/`. More:
[Raspberry Pi](docs/raspberry-pi.md).

**Any board** (64-bit or 32-bit Raspberry Pi OS, Debian 12 or newer; arm64, armhf or x86_64): this
line installs the latest release, and running it again updates to the newest one:

```sh
curl -fsSL https://github.com/Harmony-NG/harmony-ng-linux/releases/latest/download/get.sh | sudo sh
```

More: [Install](docs/install.md).

## How it fits with harmony-ng

The firmware is harmony-ng's: it is pinned as a submodule in `core/`, and built with core's
`compile_all.sh host` target. This project brings only what differs from a Hub:

| | Here | Hub (core) |
|---|---|---|
| IR | `src/ir_lirc.c`: the kernel's LIRC devices (`/dev/lirc*`) | `ir_i2s.c`: `/dev/i2s` |
| Platform | `src/platform_linux.h` (core's `platform.h` hooks) | `platform.h`: the Hub's answers |
| Install | `install/`: systemd units, `install.sh` | the Hub's init and OTA |

Core keeps no Linux-specific code; changes core needs go there as pull requests.

## What the operating system does instead

| | Hub | Linux |
|---|---|---|
| Wi-Fi, Ethernet, network settings | web UI (`network_manager.sh`, `wpa_cli`) | the OS (Raspberry Pi Imager, NetworkManager); the routes answer 501 |
| Hostname | set from the hub name | unchanged |
| Clock | SNTP in hub_daemon | the OS (systemd-timesyncd) |
| Updates | OTA (`update.sh`) | from the web UI too, with this project's `update.sh`: signed `linux-<arch>` releases only, the old release back when hub_daemon does not start ¹ ([Install](docs/install.md#updates)). Or the `get.sh` line again |
| Factory reset, USB storage, kernel packages | Hub scripts | 501 |
| Reboot | `safe_reboot.sh` | `systemctl reboot` |
| hub_id | mfg partition (else the ath0 MAC) | the Wi-Fi adapter's MAC (else the default route's adapter) |
| IR | `/dev/i2s` | the kernel's LIRC devices (`/dev/lirc*`) |
| Bluetooth | CSR8811 over BCSP | a controller over the HCI user channel: `hci0`, or another from the next harmony-ng release ² ([Bluetooth adapter](docs/other-boards.md#bluetooth-adapter)) |
| RF remotes | CC2544 on SPI (`/dev/rfspi`) | an nRF52840 USB dongle (`/dev/harmony-rf`) from the next harmony-ng release ² ([RF remotes](docs/rf-remotes.md)) |
| Plugins | all | the plugin store's `linux-arm64`, `linux-armhf` and `linux-x86_64` builds, and `"platform": "any"` ones. `ps5-wake`'s cold wake needs a CSR Bluetooth controller ([other boards](docs/other-boards.md#waking-a-playstation)) |

¹ From the first harmony-ng release with harmony-ng#960 (in review): until then the update routes
answer 501, and the `get.sh` line updates.
² Already in harmony-ng's `main`; a new harmony-ng release reaches harmony-ng-linux by itself within
6 hours ([MAINTAINING.md](MAINTAINING.md#releases)).

`GET /api/system-info` reports `"platform": "linux"`. The reporting routes (`/api/network-status`,
`/api/update-status`, `GET /api/usb-storage`) still answer.

## Status

**Work in progress.** Builds and tests run on arm64, armhf (under qemu) and x86_64, in containers,
with the kernel's `rc-loopback` IR device and BlueZ's virtual Bluetooth controllers. The first
hardware tests are on a Raspberry Pi 3A+, in a 3D-printed case.

A possible future RISC-V Linux target, the ESP32-S31, is tracked in
[discussion #7](https://github.com/Harmony-NG/harmony-ng-linux/discussions/7), for when boards and
Espressif's Linux BSP mature.

## Documentation

- [Install](docs/install.md): `get.sh`, `install.sh`, the services, uninstalling, logs
- [Raspberry Pi](docs/raspberry-pi.md): the image, IR wiring, Bluetooth, the case
- [Other boards](docs/other-boards.md): USB and built-in IR, a second Bluetooth adapter, ps5-wake
- [TV box: X96 Air P3](docs/tv-box-x96-air.md): Debian on an Amlogic S905X3 box, its IR receiver, Ethernet/Wi-Fi failover
- [RF remotes](docs/rf-remotes.md): Harmony RF remotes with an nRF52840 USB dongle
- [Building](docs/building.md): build from source, cross-compile, tests
- [MAINTAINING.md](MAINTAINING.md): core updates, releases, moving into the organization

## License

MIT, as harmony-ng. Logitech, Harmony, and related marks are trademarks or registered trademarks of
Logitech Europe S.A. This project is not affiliated with, sponsored by, or endorsed by Logitech.
