#!/usr/bin/env python3
"""remote_play against the fake PS5 of the plugin ps5-remote: takes over the plugin's registration, wakes the
console from rest mode, logs in, and the buttons arrive. The fake one sends no picture.
Not in tests/run.sh, and so not in CI: it needs remote-play/build.sh's program (chiaki-ng) and a checkout
of harmony-ng-plugins. Run it by hand after a change in remote-play/.

    test_remote_play.py PATH/remote_play PATH/harmony-ng-plugins/ps5-remote
"""
import json
import os
import subprocess
import sys
import tempfile
import time

binary = os.path.abspath(sys.argv[1])
sys.path.insert(0, sys.argv[2])
import test_fake_ps5 as fake  # noqa: E402


class PS5(fake.FakePS5):
    def _send_tak_ctrl_data(self, seq_num, channel, pb):
        """with the fields that chiaki-ng requires"""
        num, data = fake.pb_field_varint, fake.pb_field_bytes
        kind = fake.pb_parse_fields(pb)[1]
        if kind == 1:  # BANG
            pb = num(1, 1) + data(3, num(1, 12) + num(2, 0) + data(5, b"") + fake.pb_parse_fields(pb)[3])
        elif kind == 13:  # STREAMINFO: one picture size, and the header of the sound
            pb = num(1, 13) + data(15, data(1, num(1, 640) + num(2, 360) + data(3, b"\0\0\0\1g")) + data(2, bytes(14)))
        super()._send_tak_ctrl_data(seq_num, channel, pb)


ps5 = PS5(disc_port=9302, sess_port=9295, stream_port=9296)
ps5.require_login_pin = False
ps5.awake = False
ps5.pending_session_id = b"TESTSESSIONID123" * 2  # letters and digits only, and short: the fake one reads no split packet


class Link:
    """Where the fake one is less exact than a console and chiaki-ng minds: a packet has the tag that the
    client gave in its INIT, the numbers start with the console's own tag, and what comes without a signature
    after the BIG is its repetition (the fake one acknowledges nothing) or an acknowledgement."""

    def __init__(self, sock):
        self.sock, self.big = sock, False

    def sendto(self, pkt, addr):
        self.sock.sendto(pkt, addr)
        if pkt[13] == 2:  # the answer to the INIT
            ps5.tak_seq_local = int.from_bytes(pkt[17:21], "big")
            ps5.tak_tag_local = int.from_bytes(pkt[1:5], "big")

    def recvfrom(self, size):
        while True:
            pkt, addr = self.sock.recvfrom(size)
            plain = pkt[0] == 0 and pkt[13] in (0, 3) and not any(pkt[5:9])
            if plain and self.big:
                continue
            self.big |= plain
            return pkt, addr

    def close(self):
        self.sock.close()


ps5.udp_tak = Link(ps5.udp_tak)
ps5.start()
tmp = tempfile.mkdtemp()
env = dict(os.environ, REMOTE_PLAY_KEYS=os.path.join(tmp, "keys"))


def run(*args, **kw):
    return subprocess.run([binary, *args], env=env, capture_output=True, text=True, timeout=20, **kw)


assert run("import", "127.0.0.1", input='{"regist_key":"x"}').returncode == 1, "half a registration"
cred = json.dumps({"regist_key": ps5.regist_key, "morning": ps5.morning.hex(), "nickname": "PS5"})
assert run("import", "127.0.0.1", input=cred).returncode == 0
assert os.stat(env["REMOTE_PLAY_KEYS"]).st_mode & 0o777 == 0o600
stream = subprocess.Popen([binary, "stream"], env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
end = time.monotonic() + 45  # chiaki-ng first measures the network on a port that the fake one has not
while ps5.ctrl_conn is None and stream.poll() is None and time.monotonic() < end:
    time.sleep(0.1)
if ps5.ctrl_conn is None:
    stream.kill()
    sys.exit(f"no session: {ps5.events}\n{stream.communicate()[1][-3000:]}")
assert [e for e in ps5.events if e[0] == "WAKEUP"], "it was in rest mode"
time.sleep(1)
for args in (["cross"], ["down", "down"], ["down", "up"], ["options"]):
    r = run("key", *args)
    assert r.returncode == 0, r.stderr
    time.sleep(0.2)
time.sleep(0.5)
stream.terminate()
want = [("Cross", True), ("Cross", False), ("Down", True), ("Down", False), ("Options", True), ("Options", False)]
assert ps5.buttons_history == want, ps5.buttons_history
print("remote_play: ok, woken, logged in,", len(want), "button events")
