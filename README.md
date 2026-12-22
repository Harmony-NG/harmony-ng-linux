# harmony-ng-linux

Run [harmony-ng](https://github.com/Harmony-NG/harmony-ng) on a Linux system with systemd instead of a
Logitech Harmony Hub: a Raspberry Pi with Raspberry Pi OS or Debian (64-bit, or 32-bit on an ARMv7
CPU or newer), or any Linux host whose kernel drives an IR LED and receiver. Activities, devices, IR,
Bluetooth (remotes and Bluetooth HID output), plugins, MQTT, Home Assistant and the web UI are
harmony-ng's own. Harmony RF remotes (Harmony Elite, Companion) work through an nRF52840 USB dongle
in place of the Hub's CC2544 radio ([RF remotes](#rf-remotes)).

**Work in progress.** Builds and tests run on arm64, armhf (under qemu) and x86_64, in containers,
with the kernel's `rc-loopback` IR device and BlueZ's virtual Bluetooth controllers. The first hardware tests are on a
Raspberry Pi 3A+, in a 3D-printed case: [3d-prints](3d-prints/).

A possible future RISC-V Linux target, the ESP32-S31, is tracked in
[discussion #7](https://github.com/dwglazer/harmony-ng-linux/discussions/7), for when boards and
Espressif's Linux BSP mature.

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
| Updates | OTA (`update.sh`) | a new release of this project, then `install.sh` again; the update routes answer 501 |
| Factory reset, USB storage, kernel packages | Hub scripts | 501 |
| Reboot | `safe_reboot.sh` | `systemctl reboot` |
| hub_id | mfg partition (else the ath0 MAC) | the Wi-Fi adapter's MAC (else the default route's adapter) |
| IR | `/dev/i2s` | the kernel's LIRC devices (`/dev/lirc*`) |
| Bluetooth | CSR8811 over BCSP | a controller (`hci0`, or another: [Bluetooth adapter](#bluetooth-adapter)) over the HCI user channel |
| RF remotes | CC2544 on SPI (`/dev/rfspi`) | an nRF52840 USB dongle (`/dev/harmony-rf`), [RF remotes](#rf-remotes) |
| Plugins | all | the plugin store's `linux-arm64`, `linux-armhf` and `linux-x86_64` builds, and `"platform": "any"` ones. `ps5-wake`'s cold wake needs a CSR Bluetooth controller ([below](#bluetooth-adapter)) |

`GET /api/system-info` reports `"platform": "linux"`. The reporting routes (`/api/network-status`,
`/api/update-status`, `GET /api/usb-storage`) still answer.

## Build

On the board, or on any machine with a compiler for the board (64-bit Raspberry Pi OS: aarch64).
On Debian or Raspberry Pi OS the build needs:

```sh
sudo apt update
sudo apt install build-essential git file
```

Then:

```sh
git clone --recurse-submodules https://github.com/dwglazer/harmony-ng-linux.git
cd harmony-ng-linux
./build.sh                                # host gcc
CC=aarch64-linux-gnu-gcc ./build.sh       # cross compiler
CC=arm-linux-gnueabihf-gcc ./build.sh     # 32-bit Arm (armhf, ARMv7 and newer)
tests/run.sh                              # unit tests (ASan, UBSan)
```

The output is in `build/output`: `hub_daemon`, `hub_fetch`, `hub_btstack`, `lib/libbearssl.so.0` and
`CORE_VERSION` (core's tag, for the web UI download).
A Pi 3A+ has 512 MB of RAM: building on another machine is quicker. CI builds arm64, armhf and x86_64
packages on every push, on Debian 12: they run on Debian 12, Raspberry Pi OS 12 and newer. A 32-bit
build always gets a 64-bit `time_t` (it works past 2038): `build.sh` adds `-D_TIME_BITS=64` when the
compiler does not default to it.

The web UI is harmony-ng's, the same for every platform: `harmony-webui-<version>.tar.gz` from the
[harmony-ng release](https://github.com/Harmony-NG/harmony-ng/releases) that matches `core/`.
`install.sh` downloads it.

## Install

On the board (64-bit or 32-bit Raspberry Pi OS, Debian 12 or newer), one line installs the latest
release, and running it again updates to the newest one:

```sh
curl -fsSL https://github.com/dwglazer/harmony-ng-linux/releases/latest/download/get.sh | sudo sh
```

It takes the package for the board's CPU (arm64, armhf or x86_64) from the
[latest release](https://github.com/dwglazer/harmony-ng-linux/releases/latest), checks it against the
release's `sha256sums.txt` and runs the package's `install/install.sh`, described below. Settings
stay. `HARMONY_LINUX_VERSION=v4.0.1-1` (before `sh`: `| sudo HARMONY_LINUX_VERSION=v4.0.1-1 sh`) takes
that release; options for install.sh go after `sh -s --` (`| sudo sh -s -- --no-start`).

### Raspberry Pi image

Each release also has a ready image: Raspberry Pi OS Lite (64-bit) with harmony-ng in it, for a Pi
3, 4, 5 or Zero 2 W. In [Raspberry Pi Imager](https://www.raspberrypi.com/software/) open App Options
and set the Content Repository to

```
https://github.com/dwglazer/harmony-ng-linux/releases/latest/download/rpi-imager.json
```

then choose "harmony-ng" as the operating system. Imager asks for the Wi-Fi network, user and hostname
as usual (the image's own hostname is `harmony`); on the first boot the image adds that Wi-Fi network
to NetworkManager itself, so a Pi without Ethernet (a 3A+) joins it. On the first boot the image installs harmony-ng
from itself, with no download, and the web UI answers at `http://<hostname>.local:8089/` once the
Pi is on the network. The image's `config.txt` already has the IR overlays below (IR LED on GPIO18,
receiver on GPIO17, analog audio off): remove them for a USB IR device. Updates then work as on any
board: run the `get.sh` line above.

The image is `harmony-ng-linux-pi-arm64.img.xz` on the release page, for any other card writer.
Imager's "Use custom" writes it too, but (Imager 2.1) without asking for Wi-Fi, user or SSH: use the
Content Repository above. It is made by `image/release-image.sh` from the release's arm64 package and
the Raspberry Pi OS Lite image that Raspberry Pi's Imager offers that day (`image/build-image.sh`
lists what it changes). A 32-bit Pi (Pi 2) uses `get.sh` on Raspberry Pi OS Lite (32-bit).

From a release package you downloaded yourself, or a checkout after `./build.sh`, on the board:

```sh
sudo sh install/install.sh
```

install.sh downloads the web UI of the harmony-ng release in `CORE_VERSION` and checks it against that
release's `sha256sums.txt` (`--www harmony-webui-<version>.tar.gz` or a folder uses that one instead,
`--no-www` keeps the installed one; a build between core tags downloads none). It installs the
programs into `/data/harmony/bin` (the Hub's layout, which every path in hub_daemon uses), the web UI
into `/cache/www`, and two services (and `hub_rf.service` for RF remotes, see
[RF remotes](#rf-remotes)):

- `hub_daemon.service`: the web UI and the API on port 8089 (`http://<hostname>.local:8089/`)
- `hub_btstack.service`: Bluetooth. It stops and disables BlueZ's `bluetooth.service`: hub_btstack
  uses the controller (`hci0`, unless [another is chosen](#bluetooth-adapter)) itself. The web UI's
  Bluetooth switch still works (the service waits while Bluetooth is off). `install.sh --uninstall`
  removes both; then `systemctl enable --now bluetooth` gives the controller back to BlueZ.
  Without BlueZ nothing else prepares the controller, so before hub_btstack starts the service
  clears Bluetooth's rfkill soft block, and on a Raspberry Pi it writes the Pi's own Bluetooth
  address once to `/data/harmony/bt_bd_addr.conf` (the controller otherwise starts with a
  placeholder address every such Pi shares). Edit that file to use another address.

It also installs `wget` when missing (plugin downloads use it). Settings stay in `/data/harmony` across
installs and an uninstall. Logs: `journalctl -u hub_daemon -u hub_btstack`, and `/tmp/hub-btstack.log`.

## RF remotes

Harmony RF remotes need a 2.4 GHz radio that talks like the Hub's CC2544. The
[harmony-ng-rf-dongle](https://github.com/Harmony-NG/harmony-ng-rf-dongle) firmware turns an nRF52840
USB dongle (Nordic PCA10059 or a compatible one) into one; its README explains how to flash it.

- `install.sh` installs `hub_rf` (when the build has it: a core with harmony-ng#953), the udev rule
  `/etc/udev/rules.d/70-harmony-rf.rules` and `hub_rf.service`. The rule names the dongle
  `/dev/harmony-rf` and starts `hub_rf` when it is plugged in; unplugging stops it.
- `hub_rf` uses the dongle through `RF_SPI_DEV=/dev/harmony-rf`. There is no Pair button
  (`RF_PAIR_BUTTON_DEV=none`): pair from the web UI, or with
  `curl -X POST 'http://127.0.0.1:8092/api/rf/pair?slot=1'`, then start pairing on the remote. A board
  with a button sets its input device in a drop-in (`systemctl edit hub_rf`).
- A remote must run a harmony-ng `remote_ui` that takes frames with sub-ID `0x13` (harmony-ng#953):
  with an older one it pairs and sends, but receives nothing from the dongle. Update it first, over
  USB or from a Harmony Hub.

Tested with a Harmony Elite on an aarch64 Linux box: pairing, buttons, activity and config sync, and
remote updates over RF. Logs: `journalctl -u hub_rf`.

## Raspberry Pi wiring

IR uses the kernel's own drivers. In `/boot/firmware/config.txt`, then reboot:

```
dtoverlay=pwm-ir-tx,gpio_pin=18   # IR LED driver (e.g. a transistor module) on GPIO18
dtoverlay=gpio-ir,gpio_pin=17     # 38 kHz IR receiver on GPIO17
dtparam=audio=off                 # GPIO18's PWM is shared with the analog audio output
```

The transmitter and the receiver are found by what they can do. With more than one, name them:
`HARMONY_LIRC_TX=/dev/lirc0,/dev/lirc2` (in IR port order) and `HARMONY_LIRC_RX=/dev/lirc1` in
`hub_daemon.service` (`Environment=`).

## Raspberry Pi 3A+ case

[3d-prints](3d-prints/) has a 3D-printable case for a Pi 3A+, as `.3mf` and `.stl`, printed with no
supports. Four versions hold the IR LED and the receiver wired as above in brackets in the lid; they
differ in height (64.5 or 40.5 mm) and in which ports are open. A fifth, 28.5 mm high, has no IR
brackets, for a USB IR device (below) or no IR. Its README lists the parts, which lid goes with
which base, and the screws.

## Boards without GPIO: USB and built-in IR

Any IR device whose kernel driver gives a `/dev/lirc` device works as well, with nothing to wire: a
transmitter must be able to send pulses, a receiver to record raw timings (mode2). See what a board
has with `ls /dev/lirc*` and `ir-ctl -f -d /dev/lirc0` (from `v4l-utils`).

- USB IR transceivers on the kernel's `mceusb` driver (Windows Media Center "eHome" and compatible
  ones) send and receive. Many have jacks for plug-in emitter cables: every emitter sends every code
  (harmony-ng's IR ports are `/dev/lirc` devices, not jacks), so place them where they reach.
- A TV box often has an IR receiver for its own remote. On many boards its driver (for example
  `meson-ir` on Amlogic boxes) gives a `/dev/lirc` receiver: harmony-ng can learn codes with it,
  with nothing to set up (tested on an S905X3 box). It cannot send.

Name the devices with `HARMONY_LIRC_TX` and `HARMONY_LIRC_RX` as above when there is more than one.

## Raspberry Pi Bluetooth

A Pi 3, 3A+, 4 or 5 has Bluetooth on board. On a Pi 3 or 3A+ Wi-Fi and Bluetooth share one antenna:
use 5 GHz Wi-Fi where you can.

## Bluetooth adapter

hub_btstack uses `hci0`. To use another controller, for example a USB dongle next to the board's
own, put its name in `/data/harmony/bt_hci_dev.conf` (`hci1`, or just `1`) and restart
`hub_btstack.service`. `Environment=BT_HCI_DEV=hci1` in `hub_btstack.service` works as well; the
file wins when both are set. `hciconfig` or `ls /sys/class/bluetooth` lists the controllers.
hub_btstack follows the setting from the core release after v4.0.1; until then it always takes `hci0`.

Waking a PlayStation from off (`ps5-wake`) borrows the console's controller address, which most
controllers cannot take. A USB dongle with a CSR8510 chip (USB ID `0a12:0001`, for example the TP-Link
UB400) can: choose it as above. Tested on an S905X3 box with a UB400 as `hci1`. That needs a ps5-wake
newer than 1.2.0.

## Updating core and releases

Both happen by themselves; [MAINTAINING.md](MAINTAINING.md#automatic-releases) has the details.

- **A new core release:** every 6 hours a workflow checks harmony-ng's releases. For a newer one it
  opens a PR moving `core/` to it. A patch or minor release (4.0.x, 4.x) merges itself once CI
  passes; a major release (5.0.0) waits for a maintainer. Once it is merged, CI publishes the
  release `v<core>-1`.
- **A change made here:** Actions → Release → Run workflow tags the next revision on the same core
  (`v4.0.1-2` after `v4.0.1-1`).

A release is core's version and this project's revision of it: `v4.0.1-1` is the first release on
harmony-ng v4.0.1, `v4.0.1-2` the next one on the same core, and a newer core starts again at `-1`.
For each such tag, CI builds and tests the three packages. If they pass, it publishes them as a GitHub
release with `get.sh`, the Raspberry Pi image, its `rpi-imager.json` and `sha256sums.txt`. That
release becomes the latest one: the one `get.sh` and Imager install. A tag that does not match
`core/` (`v4.0.2-1` while core is v4.0.1) fails before anything is published.

Each package records its release in `RELEASE` and the repository it was built in in `REPOSITORY`;
install.sh copies `RELEASE` to `/data/harmony/RELEASE`.

## License

MIT, as harmony-ng. Logitech, Harmony, and related marks are trademarks or registered trademarks of
Logitech Europe S.A. This project is not affiliated with, sponsored by, or endorsed by Logitech.
