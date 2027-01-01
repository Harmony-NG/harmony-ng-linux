# Building

Release packages are built by CI ([Install](install.md) uses them). Build from source to change
something, or for a CPU with no package.

## Requirements

On the board, or on any machine with a compiler for the board (64-bit Raspberry Pi OS: aarch64).
On Debian or Raspberry Pi OS the build needs:

```sh
sudo apt update
sudo apt install build-essential git file
```

## Build and test

```sh
git clone --recurse-submodules https://github.com/Harmony-NG/harmony-ng-linux.git
cd harmony-ng-linux
./build.sh                                # host gcc
CC=aarch64-linux-gnu-gcc ./build.sh       # cross compiler
CC=arm-linux-gnueabihf-gcc ./build.sh     # 32-bit Arm (armhf, ARMv7 and newer)
tests/run.sh                              # unit tests (ASan, UBSan)
```

The output is in `build/output`: `hub_daemon`, `hub_fetch`, `hub_btstack`, `lib/libbearssl.so.0` and
`CORE_VERSION` (core's tag, for the web UI download), and `hub_rf` with a core that builds it
(harmony-ng#953). Then install it with [`install.sh`](install.md#installsh).

## Notes

- A Pi 3A+ has 512 MB of RAM: building on another machine is quicker.
- CI builds arm64, armhf and x86_64 packages for every pull request and push to `main`, on Debian 12: they run on Debian 12,
  Raspberry Pi OS 12 and newer.
- A 32-bit build always gets a 64-bit `time_t` (it works past 2038): `build.sh` adds
  `-D_TIME_BITS=64` when the compiler does not default to it.
- The web UI is harmony-ng's, the same for every platform: `harmony-webui-<version>.tar.gz` from the
  [harmony-ng release](https://github.com/Harmony-NG/harmony-ng/releases) that matches `core/`.
  `install.sh` downloads it.
