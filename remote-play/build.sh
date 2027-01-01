#!/bin/sh
# Builds ./remote_play with chiaki-ng's library. On Debian first:
#   apt install build-essential cmake ninja-build git pkgconf libssl-dev libevent-dev libjson-c-dev \
#     libminiupnpc-dev libcurl4-openssl-dev protobuf-compiler python3-protobuf python3-setuptools
# JOBS=2 by default: a Raspberry Pi runs out of memory with more.
set -e
cd "$(dirname "$0")"
REV=def191b
B="${BUILD_DIR:-build}"
mkdir -p "$B"
if [ ! -d "$B/chiaki-ng" ]; then
  git clone -q --filter=blob:none https://github.com/streetpea/chiaki-ng.git "$B/chiaki-ng"
  git -C "$B/chiaki-ng" checkout -q "$REV"
  git -C "$B/chiaki-ng" submodule update -q --init --depth 1 third-party/nanopb third-party/jerasure third-party/gf-complete
fi
off=""
for o in TESTS CLI GUI SETSU STEAMDECK_NATIVE SPEEX FFMPEG_DECODER PI_DECODER STEAM_SHORTCUT; do off="$off -DCHIAKI_ENABLE_$o=OFF"; done
cmake -S "$B/chiaki-ng" -B "$B/lib" -G Ninja -DCMAKE_BUILD_TYPE=Release $off -DCHIAKI_LIB_ENABLE_OPUS=OFF \
  -DCHIAKI_USE_SYSTEM_JERASURE=OFF -DCHIAKI_USE_SYSTEM_NANOPB=OFF -DCHIAKI_USE_SYSTEM_CURL=ON
ninja -C "$B/lib" -j "${JOBS:-2}" chiaki-lib
${CC:-cc} -O2 -Wall -Wextra -I"$B/chiaki-ng/lib/include" -I"$B/lib/lib/include" -o remote_play remote_play.c \
  -Wl,--start-group $(find "$B/lib" -name '*.a') -Wl,--end-group \
  $(pkg-config --libs libevent json-c miniupnpc libcurl libcrypto) -lpthread -lm
echo "built: $PWD/remote_play"
