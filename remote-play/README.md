# PS5 Remote Play on a screen remote

`remote_play` shows a PS5's picture on a Harmony Elite and sends controller buttons to it. It is a
separate program because it uses [chiaki-ng](https://github.com/streetpea/chiaki-ng)'s library: this
folder is under chiaki-ng's licence ([AGPL-3.0-only with its OpenSSL exception](LICENSE)), the rest of this
repository is not.

**State: tried with a real PS5 and a Harmony Elite over the nRF52840 dongle:** 14.5 pictures per second for ten
minutes, with the buttons and the left stick. It is enough for a menu, not to play a game. A PS5 user with a login
PIN is not supported.

    ./build.sh                                          # needs cmake, protobuf for Python, OpenSSL headers

Register once, one of:

    sudo ./remote_play register PS5_ADDRESS ACCOUNT_ID PIN  # PIN: PS5 Settings, System, Remote Play, Link Device
    sudo ./remote_play import PS5_ADDRESS < cred-PS5_ADDRESS.json
                                                        # the registration of the plugin ps5-remote, from
                                                        # /data/harmony/plugin-data/ps5-remote on the Hub
    sudo ./remote_play key cross                        # while the picture runs; also "down" and "up"

In `/etc/harmony-video.json` ([RF remotes](../docs/rf-remotes.md#a-camera-on-the-remotes-screen)), under
`cameras`. The remote's Back key closes the picture, so Circle is another key here. With
`"rotate": true` (`transpose=1`, sideways for the 9:16 screen), `harmony_video.py` automatically
rotates `up`/`down`/`left`/`right` and `lstick_*` to match (set `"rotate_keys": false` to disable):

    "ps5": { "command": ["/data/harmony/bin/remote_play", "stream"], "slot": 1, "seconds": 3600, "rotate": true,
             "key_socket": "/run/harmony-remote-play.sock",
             "keys": { "DirectionUp": "lstick_up", "DirectionDown": "lstick_down",
                       "DirectionLeft": "lstick_left", "DirectionRight": "lstick_right",
                       "RockerUp": "up", "RockerDown": "down", "Ha2": "left", "Ha4": "right",
                       "Select": "cross", "Red": "circle", "Green": "triangle", "Yellow": "square", "Blue": "touchpad",
                       "Menu": "options", "Info": "create", "Guide": "ps", "Rewind": "l1", "FastForward": "r1" } }

The PS5 is woken from rest mode. One that is off does not answer.
