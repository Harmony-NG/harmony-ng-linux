# Raspberry Pi

## The image

Each release has a ready image: Raspberry Pi OS Lite (64-bit) with harmony-ng in it, for a Pi 3, 4,
5 or Zero 2 W. In [Raspberry Pi Imager](https://www.raspberrypi.com/software/) open App Options and
set the Content Repository to

```
https://github.com/Harmony-NG/harmony-ng-linux/releases/latest/download/rpi-imager.json
```

then choose "harmony-ng" as the operating system. Imager asks for the Wi-Fi network, user and
hostname as usual (the image's own hostname is `harmony`).

- On the first boot the image adds that Wi-Fi network to NetworkManager itself, so a Pi without
  Ethernet (a 3A+) joins it.
- It installs harmony-ng from itself, with no download, and the web UI answers at
  `http://<hostname>.local:8089/` once the Pi is on the network.
- Its `config.txt` already has the [IR overlays](#ir-wiring) (IR LED on GPIO18, receiver on
  GPIO17, analog audio off): remove them for a [USB IR device](other-boards.md#ir-without-gpio-usb-and-built-in-receivers).
- Updates then work as on any board: run the [`get.sh` line](install.md#getsh).

The image is `harmony-ng-linux-pi-arm64.img.xz` on the release page, for any other card writer.
Imager's "Use custom" writes it too, but (Imager 2.1) without asking for Wi-Fi, user or SSH: use the
Content Repository above. It is made by `image/release-image.sh` from the release's arm64 package and
the Raspberry Pi OS Lite image that Raspberry Pi's Imager offers that day (`image/build-image.sh`
lists what it changes).

A 32-bit Pi (Pi 2) uses [`get.sh`](install.md#getsh) on Raspberry Pi OS Lite (32-bit).

## IR wiring

IR uses the kernel's own drivers. In `/boot/firmware/config.txt` (the image has these already), then
reboot:

```
dtoverlay=pwm-ir-tx,gpio_pin=18   # IR LED driver (e.g. a transistor module) on GPIO18
dtoverlay=gpio-ir,gpio_pin=17     # 38 kHz IR receiver on GPIO17
dtparam=audio=off                 # GPIO18's PWM is shared with the analog audio output
```

The transmitter and the receiver are found by what they can do. With more than one, name them
([choosing IR devices](other-boards.md#choosing-ir-devices)).

## Bluetooth

A Pi 3, 3A+, 4, 5 or Zero 2 W has Bluetooth on board, and hub_btstack uses it with nothing to set up.
On a Pi 3, 3A+ or Zero 2 W Wi-Fi and Bluetooth share one antenna: use 5 GHz Wi-Fi where you can (the
Zero 2 W has 2.4 GHz only). To use a USB adapter instead, see
[Bluetooth adapter](other-boards.md#bluetooth-adapter).

## HDMI-CEC

The [hdmi-cec](https://github.com/Harmony-NG/harmony-ng-plugins/tree/main/hdmi-cec) plugin uses the
Pi's HDMI port to control the TV, receiver and players on the HDMI chain, with their real power
state and volume. It needs `/dev/cec0`, which Raspberry Pi OS has on every Pi with HDMI; other
boards with a kernel CEC adapter work too.

It is Linux only, and the plugin store does not list Linux-only plugins yet. Until it does:

1. Download `hdmi-cec-plugin-linux-<arch>.tar.gz` for your CPU (`arm64` for the image) from the
   [latest hdmi-cec release](https://github.com/Harmony-NG/harmony-ng-plugins/releases?q=hdmi-cec).
2. On the web app's plugins page, open **Install another way**, then **Upload an archive**, and
   choose the file.
3. Follow the plugin's [setup](https://github.com/Harmony-NG/harmony-ng-plugins/tree/main/hdmi-cec#setup).

An uploaded plugin is not updated from the store: upload the next release the same way.

## Pi Zero 2 W

The cheapest Pi that runs the image. It has the same processor family and memory (512 MB) as the
tested Pi 3A+, so it should work the same way, but it has not been tested yet. What differs:

- **HDMI-CEC:** its HDMI port is mini-HDMI, so the [hdmi-cec](#hdmi-cec) plugin needs a mini-HDMI to
  HDMI adapter or cable.
- **IR wiring:** it has no pin header. Solder one on, or buy the Zero 2 WH, which comes with one.
- **USB:** one micro-USB port for devices (the other is power only). A USB IR transceiver, the
  nRF52840 dongle or a USB Bluetooth adapter needs a micro-USB OTG adapter, and more than one of them
  a hub too.
- **Wi-Fi:** 2.4 GHz only, on the antenna that Bluetooth uses too, so a Bluetooth remote may answer
  more slowly on a busy network.
- It has its own [case](#case), with a lid for IR wires to modules outside it.

## Case

[3d-prints](../3d-prints/) has 3D-printable cases, as `.3mf` and `.stl`:

- **Pi 3A+** ([pi-3a-plus](../3d-prints/pi-3a-plus/)), printed with no supports. Four versions hold
  the IR LED and the receiver, wired as above, in brackets in the lid; they differ in height (64.5 or
  40.5 mm) and in which ports are open. A fifth, 28.5 mm high, has no IR brackets, for a USB IR device
  or no IR. Its README lists the parts, which lid goes with which base, and the screws.
- **Pi Zero 2 W** ([pi-zero-2w](../3d-prints/pi-zero-2w/)): a snap-fit case, 70.6 × 35.6 mm, with
  every port open. Its closed lid is for a USB IR device or no IR; its GPIO lid has a slot for the
  Dupont wires to IR modules outside the case.
