# Other boards

Any Linux host with systemd runs harmony-ng-linux ([Install](install.md)). What a board needs is
IR devices the kernel drives and, for Bluetooth, a controller. A Raspberry Pi has its own page:
[Raspberry Pi](raspberry-pi.md).

## IR without GPIO: USB and built-in receivers

Any IR device whose kernel driver gives a `/dev/lirc` device works, with nothing to wire: a
transmitter must be able to send pulses, a receiver to record raw timings (mode2). See what a board
has with `ls /dev/lirc*` and `ir-ctl -f -d /dev/lirc0` (from `v4l-utils`).

- USB IR transceivers on the kernel's `mceusb` driver (Windows Media Center "eHome" and compatible
  ones) send and receive. Many have jacks for plug-in emitter cables: every emitter sends every code
  (harmony-ng's IR ports are `/dev/lirc` devices, not jacks), so place them where they reach.
- A TV box often has an IR receiver for its own remote. On many boards its driver (for example
  `meson-ir` on Amlogic boxes) gives a `/dev/lirc` receiver: harmony-ng can learn codes with it,
  with nothing to set up (tested on an S905X3 box). It cannot send.

## Choosing IR devices

The transmitter and the receiver are found by what they can do. With more than one, name them in
`hub_daemon.service` (`Environment=`, or a drop-in with `systemctl edit hub_daemon`):
`HARMONY_LIRC_TX=/dev/lirc0,/dev/lirc2` (in IR port order) and `HARMONY_LIRC_RX=/dev/lirc1`.

## Bluetooth adapter

hub_btstack uses `hci0`. To use another controller, for example a USB dongle next to the board's
own, put its name in `/data/harmony/bt_hci_dev.conf` (`hci1`, or just `1`) and restart
`hub_btstack.service`. `Environment=BT_HCI_DEV=hci1` in `hub_btstack.service` works as well; the
file wins when both are set. Only the file reaches the web UI's system info, though, which runs in
hub_daemon: with `BT_HCI_DEV` alone it reports `hci0`. `hciconfig` or `ls /sys/class/bluetooth`
lists the controllers.

hub_btstack follows the setting from the next harmony-ng release (after v4.0.1); until then it
always takes `hci0`.

## Waking a PlayStation

Waking a PlayStation from off (`ps5-wake`) borrows the console's controller address, which most
controllers cannot take. A USB dongle with a CSR8510 chip (USB ID `0a12:0001`, for example the TP-Link
UB400) can: choose it as [above](#bluetooth-adapter). Tested on an S905X3 box with a UB400 as `hci1`.
That needs ps5-wake 1.4.0 or newer, from the plugin store.

## Board guides & network failover

- **X96 Air P3 (Amlogic S905X3, Debian Trixie):** [TV box install guide](tv-box-x96-air.md).
- **Ethernet / Wi-Fi auto-failover (same static IP):** `setup_failover.sh` (opt-in NetworkManager dispatcher helper,
  installed in `/data/harmony/bin`); see [the TV box guide](tv-box-x96-air.md#ethernet--wi-fi-auto-failover-same-static-ip)
  for how to set up the connections. Example:
  `sudo /data/harmony/bin/setup_failover.sh --eth eth0 --wifi wlan0 --ip 192.168.1.50/24 --gw 192.168.1.1 --dry-run`