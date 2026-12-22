# RF remotes

Harmony RF remotes (Harmony Elite, Companion) need a 2.4 GHz radio that talks like the Hub's CC2544.
The [harmony-ng-rf-dongle](https://github.com/Harmony-NG/harmony-ng-rf-dongle) firmware turns an
nRF52840 USB dongle (Nordic PCA10059 or a compatible one) into one. Take the DFU package from its
[latest release](https://github.com/Harmony-NG/harmony-ng-rf-dongle/releases/latest); its
[README](https://github.com/Harmony-NG/harmony-ng-rf-dongle#flash) explains how to flash it. This works on any board, not only a Raspberry Pi.

`hub_rf` comes with core's harmony-ng#953, which is in harmony-ng's `main`: the first harmony-ng
release with it brings `hub_rf` into this project's packages by itself. Until then a package has no
`hub_rf`, and install.sh installs none of the below.

## Setup

- `install.sh` installs `hub_rf`, the udev rule `/etc/udev/rules.d/70-harmony-rf.rules` and
  `hub_rf.service`. The rule names the dongle `/dev/harmony-rf` and starts `hub_rf` when it is
  plugged in; unplugging stops it.
- `hub_rf` uses the dongle through `RF_SPI_DEV=/dev/harmony-rf`.
- To flash or update the dongle firmware from its latest release, run
  `sudo /data/harmony/bin/flash_rf_dongle.sh` (`--dry-run` shows the steps, `--version <tag>` picks a
  release). It needs `nrfutil`: `uv tool install --python 3.9 nrfutil==6.1.7`, or Nordic's current
  nrfutil with nrf5sdk-tools (Debian 12/13 refuse a system-wide `pip install`).
- `hub_rf.service` asks the dongle for the version it runs (console command `v`) before `hub_rf`
  starts and writes it to `/data/harmony/rf_dongle_version`, so it is right also for a dongle flashed
  by hand or replaced.

## Pairing

There is no Pair button (`RF_PAIR_BUTTON_DEV=none`): pair from the web UI, or with

```sh
curl -X POST 'http://127.0.0.1:8092/api/rf/pair?slot=1'
```

then start pairing on the remote. A board with a button sets its input device in a drop-in
(`systemctl edit hub_rf`): `Environment=RF_PAIR_BUTTON_DEV=/dev/input/eventN`.

## Activities

A Linux build keeps up to 64 activities, but an RF remote shows only the first 24: the config push
stops at core's `RF_MAX_ACTIVITIES` (the Hub's own limit, and what the remote's firmware takes).
Activities after the 24th work from the web UI and the apps, not from the remote.

## The remote's firmware

A remote must run a harmony-ng `remote_ui` that takes frames with sub-ID `0x13` (harmony-ng#953):
with an older one it pairs and sends, but receives nothing from the dongle. Update it first, over
USB or from a Harmony Hub.

## Tested

With a Harmony Elite on an aarch64 Linux box: pairing, buttons, activity and config sync, and remote
updates over RF. Logs: `journalctl -u hub_rf`.
