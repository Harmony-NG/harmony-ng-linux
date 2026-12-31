# Install

On a Raspberry Pi, the [Raspberry Pi image](raspberry-pi.md#the-image) is the easiest start. On any
other board, or a Pi that already runs Raspberry Pi OS, use `get.sh`.

## get.sh

On the board (64-bit or 32-bit Raspberry Pi OS, Debian 12 or newer, Ubuntu 24.04 or newer), one line
installs the latest release, and running it again updates to the newest one:

```sh
curl -fsSL https://github.com/Harmony-NG/harmony-ng-linux/releases/latest/download/get.sh | sudo sh
```

It takes the package for the board's CPU (arm64, armhf or x86_64) from the
[latest release](https://github.com/Harmony-NG/harmony-ng-linux/releases/latest), checks it against the
release's `sha256sums.txt` and runs the package's `install/install.sh`, described below. Settings
stay.

- `HARMONY_LINUX_VERSION=v4.0.1-1` (before `sh`: `| sudo HARMONY_LINUX_VERSION=v4.0.1-1 sh`) takes
  that release.
- Options for install.sh go after `sh -s --` (`| sudo sh -s -- --no-start`).

## install.sh

From a release package you downloaded yourself, or a checkout after `./build.sh`
([Building](building.md)), on the board:

```sh
sudo sh install/install.sh
```

install.sh downloads the web UI of the harmony-ng release in `CORE_VERSION` and checks it against that
release's `sha256sums.txt`. `--www harmony-webui-<version>.tar.gz` or a folder uses that one instead,
and `--no-www` keeps the installed one; a build between core tags downloads none.

It installs the programs into `/data/harmony/bin` (the Hub's layout, which every path in hub_daemon
uses), the web UI into `/cache/www`, and two services:

- `hub_daemon.service`: the web UI and the API on port 8089 (`http://<hostname>.local:8089/`).
- `hub_btstack.service`: Bluetooth.
  - It stops and disables BlueZ's `bluetooth.service`: hub_btstack uses the controller (`hci0`,
    unless [another is chosen](other-boards.md#bluetooth-adapter)) itself.
  - The web UI's Bluetooth switch still works (the service waits while Bluetooth is off).
  - Without BlueZ nothing else prepares the controller, so before hub_btstack starts, the service
    clears Bluetooth's rfkill soft block. On a Raspberry Pi it also writes the Pi's own Bluetooth
    address once to `/data/harmony/bt_bd_addr.conf` (the controller otherwise starts with a
    placeholder address every such Pi shares). Edit that file to use another address.

With a build that has `hub_rf`, it also installs `hub_rf.service` and a udev rule for
[RF remotes](rf-remotes.md). For [online updates](#updates) it installs `update.sh` and
`hub_ota_verify`, and records the installed release in `/data/harmony/VERSION`.

It also installs `wget` when missing (plugin downloads use it).

## Updates

Two ways, and settings stay with both:

- **From the web UI**, as on a Hub: its update page checks for a newer release and installs it.
  This works from v4.1.3-1, the first release built on a core with harmony-ng#960. On v4.0.1-1 the
  update page answers 501: update once with the `get.sh` line.
  - Only a release signed with harmony-ng-linux's key, for this board's CPU (`linux-arm64`,
    `linux-armhf` or `linux-x86_64`), is installed. A Hub's release, or one changed after signing,
    is refused with nothing changed.
  - The update waits for an activity switch to finish, keeps the installed release in
    `/data/harmony/.rollback`, installs the new one (programs, scripts, services, the web UI) and
    restarts the services. If hub_daemon doesn't come back with the new version within 90 s, the
    old release goes back.
  - Releases are numbered per harmony-ng version: v4.0.1-2 is newer than v4.0.1-1, and v4.0.2-1
    newer than both. There are no beta or development builds: every update channel gets the
    releases.
  - The log of the last update: `/tmp/update_apply.log`.
- **With the [`get.sh` line](#getsh)** again, which installs the latest release.

## Uninstall

```sh
sudo sh install/install.sh --uninstall
```

removes the programs and the services. Then `systemctl enable --now bluetooth` gives the Bluetooth
controller back to BlueZ. Settings stay in `/data/harmony` across installs and an uninstall, and the
web UI stays in `/cache/www`.

## Logs

```sh
journalctl -u hub_daemon -u hub_btstack -u hub_rf
```

hub_btstack also writes `/tmp/hub-btstack.log`.
