# harmony-ng-linux

Everything [harmony-ng](https://harmony-ng.dev) ([GitHub](https://github.com/Harmony-NG/harmony-ng))
does, without a Logitech Harmony Hub. Logitech no longer makes Harmony products; this project runs
harmony-ng on Linux: any host with systemd running Debian 12 or newer (Raspberry Pi OS included) or
Ubuntu 24.04 or newer, on x86_64, arm64, or 32-bit ARMv7 or newer. A home server you already run
works; if you have no Linux box, a Raspberry Pi is the cheapest hardware for it. For IR, the kernel
drives an IR LED and receiver (GPIO pins or USB). Activities, devices, IR, Bluetooth, plugins, MQTT,
Home Assistant and the web UI are harmony-ng's own.

**Have a Harmony Hub?** This project is for running harmony-ng without one. To put harmony-ng on a
Hub, use the official installer for Windows, macOS or Linux from
[harmony-ng.dev](https://harmony-ng.dev/#downloads).

## Features

- **IR:** an IR LED and receiver on a Raspberry Pi's GPIO pins ([Raspberry Pi](docs/raspberry-pi.md#ir-wiring)),
  or any IR device with a kernel LIRC driver: USB transceivers, a TV box's own receiver
  ([other boards](docs/other-boards.md#ir-without-gpio-usb-and-built-in-receivers)).
- **Bluetooth:** remotes and Bluetooth HID output, on the board's own controller or a USB adapter
  ([other boards](docs/other-boards.md#bluetooth-adapter)).
- **Harmony RF remotes** (Harmony Elite, Companion) through an nRF52840 USB dongle in place of the
  Hub's CC2544 radio ([RF remotes](docs/rf-remotes.md)), from v4.1.3-1.
- **Plugins** from the plugin store's `linux-arm64`, `linux-armhf` and `linux-x86_64` builds, and the
  Linux-only **HDMI-CEC** plugin, which uses a Pi's HDMI port to control and read the power, volume
  and input of the TV, receiver and players. It is not in the plugin store yet: install it from its
  release ([HDMI-CEC](docs/raspberry-pi.md#hdmi-cec)).
- **A ready Raspberry Pi image** for Raspberry Pi Imager, and 3D-printable cases for a
  [Pi 3A+ and a Pi Zero 2 W](3d-prints/).

## Quick start

**Already have a Linux box?** A Debian or Ubuntu server you already run works as it is (tested on
Ubuntu Server 24.04, bare metal on an Intel J-series mini PC, with its own Bluetooth). The only thing to buy is a Bluetooth LE remote, plus a USB
Bluetooth adapter (about $10) if the server has no Bluetooth
([Bluetooth adapter](docs/other-boards.md#bluetooth-adapter)). Go straight to [Install](#install).

**Starting from nothing?** A Raspberry Pi is the cheapest Linux hardware for it. The cheapest setup
is a Pi Zero 2 W, a microSD card and a Bluetooth remote, about $35 to $50. The Zero 2 W is not tested
yet, and HDMI-CEC on it needs a mini-HDMI adapter ([Pi Zero 2 W](docs/raspberry-pi.md#pi-zero-2-w)).
The tested board is a Pi 3A+: about $55 to $70 for the same setup. Either controls devices over the
network and HDMI-CEC. Add one of the IR options to learn and send IR codes as a Harmony Hub does.

| Part | Needed | About | Where |
| :--- | :--- | :--- | :--- |
| **Raspberry Pi**: a Pi 3 (Model B, B+ or A+; tested on a 3A+), or a Zero 2 W (cheapest, not tested yet; [differences](docs/raspberry-pi.md#pi-zero-2-w)). A Pi 4 or 5 works too | Required | $15 – $45 | [Zero 2 W: Raspberry Pi resellers](https://www.raspberrypi.com/products/raspberry-pi-zero-2-w/) · Pi 3: [Micro Center](https://www.microcenter.com/product/601561/raspberry-pi-3-model-b) · [Amazon](https://www.amazon.com/dp/B0BNJPL4MW) · [Raspberry Pi resellers](https://www.raspberrypi.com/products/raspberry-pi-3-model-b-plus/) · [eBay](https://www.ebay.com/sch/i.html?_nkw=raspberry+pi+3) |
| **Power supply** (micro-USB, 5 V, at least 2.5 A, for a Pi 3 or Zero 2 W) | Required | $0 – $10 | a phone charger you already have works if it gives 2.5 A, or buy one: [Micro Center](https://www.microcenter.com/product/510437/micro-connectors-micro-usb-5v-25a-power-adapter-with-on-off-switch-for-raspberry-pi) · [Amazon](https://www.amazon.com/dp/B00MARDJZ4) · [official](https://www.raspberrypi.com/products/micro-usb-power-supply/) |
| **microSD card** (16 or 32 GB, Class 10 / U1) | Required | $7 – $10 | any brand: [Best Buy](https://www.bestbuy.com/site/searchpage.jsp?st=32gb+microsd) · [Walmart](https://www.walmart.com/search?q=32gb+microsd) · [Amazon](https://www.amazon.com/s?k=32gb+microsd+card) |
| **Bluetooth remote**: onn. Google TV voice remote (tested) | Recommended: the web app works as a remote too | $13 – $15 | [Walmart](https://www.walmart.com/ip/13709308534) · [eBay](https://www.ebay.com/sch/i.html?_nkw=onn+google+tv+voice+remote) · [Amazon (a compatible replacement)](https://www.amazon.com/dp/B0CWD5R4JV) |
| **IR, wired to the Pi**: 38 kHz IR receiver and transmitter modules, with DuPont wires (tested) | Optional: IR send and learn | $8 – $12 | [Amazon](https://www.amazon.com/s?k=38khz+ir+receiver+transmitter+module+kit) · [eBay](https://www.ebay.com/sch/i.html?_nkw=38khz+ir+receiver+transmitter+module+kit) · [Micro Center](https://www.microcenter.com/product/655599/sparkfun-electronics-infrared-control-kit) (bare receivers and LEDs with resistors, not modules). [Wiring](docs/raspberry-pi.md#ir-wiring) |
| **IR over USB**: a Windows Media Center (`mceusb`) transceiver, or the [Irdroid USB transceiver](https://irdroid.com/diy-store/) (kernel `ir_toy` driver). Should work: not tested yet | Optional: IR send and learn, no wiring | $15 – $35 | [Amazon](https://www.amazon.com/s?k=mce+usb+ir+transceiver+blaster) · [eBay](https://www.ebay.com/sch/i.html?_nkw=mceusb+ir+transceiver) · [Irdroid](https://irdroid.com/diy-store/). Many MCE receivers only receive: for sending, pick one with IR blaster jacks. [USB IR](docs/other-boards.md#ir-without-gpio-usb-and-built-in-receivers) |
| **nRF52840 USB dongle** (Nordic PCA10059), for Harmony Elite and Companion RF remotes | Optional | $10 – $15 | [Nordic](https://www.nordicsemi.com/Products/Development-hardware/nRF52840-Dongle) · [Amazon](https://www.amazon.com/s?k=nrf52840+dongle+pca10059) (make sure it is the PCA10059). [RF remotes](docs/rf-remotes.md) |
| **Case** for a Pi 3A+ (holders for the IR LED and receiver) or a Pi Zero 2 W | Optional | 3D print | [3d-prints](3d-prints/) |

Prices are rough, in US dollars; any equivalent part works. Micro Center, Best Buy and Walmart
stock varies by store: check before you go. We found no store chain with the USB IR options or the
nRF52840 dongle. IR parts need a kernel LIRC driver: see [other boards](docs/other-boards.md#ir-without-gpio-usb-and-built-in-receivers).

### Install

**Raspberry Pi (3, 4, 5, Zero 2 W):** in [Raspberry Pi Imager](https://www.raspberrypi.com/software/),
open App Options and set the Content Repository to

```
https://github.com/Harmony-NG/harmony-ng-linux/releases/latest/download/rpi-imager.json
```

choose "harmony-ng" as the operating system, and enter the Wi-Fi network, user and hostname as usual.
After the first boot the web UI is at `http://<hostname>.local:8089/`. More:
[Raspberry Pi](docs/raspberry-pi.md).

**Any board** (64-bit or 32-bit Raspberry Pi OS, Debian 12 or newer, Ubuntu 24.04 or newer; arm64, armhf or x86_64): this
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
| Updates | OTA (`update.sh`) | from the web UI too, with this project's `update.sh`: signed `linux-<arch>` releases only, the old release back when hub_daemon does not start, from v4.1.3-1 ¹ ([Install](docs/install.md#updates)). Or the `get.sh` line again |
| Factory reset, USB storage, kernel packages | Hub scripts | 501 |
| Reboot | `safe_reboot.sh` | `systemctl reboot` |
| hub_id | mfg partition (else the ath0 MAC) | the Wi-Fi adapter's MAC (else the default route's adapter) |
| IR | `/dev/i2s` | the kernel's LIRC devices (`/dev/lirc*`) |
| Bluetooth | CSR8811 over BCSP | a controller over the HCI user channel: `hci0` or another ([Bluetooth adapter](docs/other-boards.md#bluetooth-adapter)) |
| RF remotes | CC2544 on SPI (`/dev/rfspi`) | an nRF52840 USB dongle (`/dev/harmony-rf`) ([RF remotes](docs/rf-remotes.md)) |
| Plugins | all | the plugin store's `linux-arm64`, `linux-armhf` and `linux-x86_64` builds, and `"platform": "any"` ones. HDMI-CEC from its release ([HDMI-CEC](docs/raspberry-pi.md#hdmi-cec)). `ps5-wake`'s cold wake needs a CSR Bluetooth controller ([other boards](docs/other-boards.md#waking-a-playstation)) |

¹ v4.1.3-1 is the first release with online updates (core v4.1.3 has harmony-ng#960). A box on
v4.0.1-1 updates once with the `get.sh` line; after that the web UI's update page works.

`GET /api/system-info` reports `"platform": "linux"`. The reporting routes (`/api/network-status`,
`/api/update-status`, `GET /api/usb-storage`) still answer.

## Status

**Work in progress.** Builds and tests run on arm64, armhf (under qemu) and x86_64, in containers,
with the kernel's `rc-loopback` IR device and BlueZ's virtual Bluetooth controllers. The first
hardware tests are on a Raspberry Pi 3A+, in a 3D-printed case, and on Ubuntu Server 24.04 on an
Intel J-series mini PC (x86_64, bare metal) with its own Bluetooth controller.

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

**Help:** for harmony-ng itself (activities, devices, the web UI, plugins), see
[harmony-ng.dev/support](https://harmony-ng.dev/support/) and the
[harmony-ng discussions](https://github.com/Harmony-NG/harmony-ng/discussions). For anything about
running it on Linux, open an [issue here](https://github.com/Harmony-NG/harmony-ng-linux/issues).

## License

MIT, as harmony-ng, except [`remote-play/`](remote-play/), which uses chiaki-ng's library and is under
[AGPL-3.0-only with an OpenSSL exception](remote-play/LICENSE); it is not in the release packages. Logitech, Harmony, and related marks are trademarks or registered trademarks of
Logitech Europe S.A. This project is not affiliated with, sponsored by, or endorsed by Logitech.
