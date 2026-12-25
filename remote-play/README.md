# PS5 Remote Play on a screen remote

`remote_play` shows a PS5's picture on a Harmony Elite and sends controller buttons to it. It is a
separate program because it uses [chiaki-ng](https://github.com/streetpea/chiaki-ng)'s library: this
folder is under chiaki-ng's licence (AGPL-3.0-only with its OpenSSL exception), the rest of this
repository is not.

**State: builds, not tried with a PS5 yet.** The remote's radio carries a few small pictures per second.
That is enough to see a menu or wake a game, not to play one.

    ./build.sh                                          # needs cmake, protobuf for Python, OpenSSL headers
    sudo ./remote_play register PS5_ADDRESS ACCOUNT_ID PIN  # PIN: PS5 Settings, System, Remote Play, Link Device
    ./remote_play key cross                             # while the picture runs; also "down" and "up"

In `/etc/harmony-video.json` ([RF remotes](../docs/rf-remotes.md#a-camera-on-the-remotes-screen)):

    "ps5": { "command": ["/data/harmony/bin/remote_play", "stream"], "slot": 1, "seconds": 3600, "rotate": true }
