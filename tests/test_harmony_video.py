#!/usr/bin/env python3
"""harmony_video.py with a fake ffmpeg and a fake hub_rf: pictures arrive whole and in order, a stream
that runs behind or had a fault goes on with a new start, closing on the remote ends the stream, the token is needed, the file must be private."""
import http.client
import http.server
import json
import os
import pathlib
import socket
import sys
import tempfile
import threading
import time

tmp = pathlib.Path(tempfile.mkdtemp())
got = []
with_keys = False
hub = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
presses = {1: [b"2 Select press", b"2 Select release", b"1 Select press", b"2 Other press"],
           2: [b"2 Select press", b"2 DirectionUp press"]}  # the release of Select got lost, and DirectionUp stays down


class Rf(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        assert self.path == "/api/rf/picture?slot=2" + ("&keys=Select,DirectionUp" if with_keys else ""), self.path
        if with_keys and len(got) in presses:
            for m in presses[len(got)]:
                hub.sendto(m, str(tmp / "keys"))
        got.append((tmp / "p.jpg").read_bytes())
        time.sleep(0.05)
        closed = len(got) >= 8
        fault = len(got) == 3
        body = json.dumps({"ok": not closed and not fault, "closed": closed, "error": ""}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


rf = http.server.HTTPServer(("127.0.0.1", 0), Rf)
threading.Thread(target=rf.serve_forever, daemon=True).start()
(tmp / "ffmpeg").write_text("""#!/usr/bin/env python3
import sys, time
for i in range(500):
    j = (b"\\0\\0\\1\\xb3S\\0\\0\\1\\xb8G" if i % 10 == 0 else b"") + b"\\0\\0\\1\\0" + b"%03d" % i + b"x" * 5000
    sys.stdout.buffer.write(j[:3000]); sys.stdout.flush()
    sys.stdout.buffer.write(j[3000:]); sys.stdout.flush()
    time.sleep(0.01)
""")
(tmp / "ffmpeg").chmod(0o755)
conf = tmp / "conf.json"
conf.write_text(json.dumps({"token": "t", "cameras": {"door": {"url": "rtsp://x", "slot": 2, "seconds": 20},
                                                        "ps5": {"command": ["cat", str(tmp / "h264")], "slot": 2, "key_socket": str(tmp / "pad"),
                                                                "keys": {"Select": "cross", "DirectionUp": "up"}}}}))
os.environ.update(PATH=f"{tmp}:{os.environ['PATH']}", HARMONY_VIDEO_CONFIG=str(conf), HARMONY_RF_PORT=str(rf.server_port),
                  HARMONY_VIDEO_PICTURE=str(tmp / "p.jpg"), HARMONY_VIDEO_KEYS=str(tmp / "keys"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "install"))
import harmony_video as hv  # noqa: E402

srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), hv.Handler)
threading.Thread(target=srv.serve_forever, daemon=True).start()


def post(path, token="t"):
    c = http.client.HTTPConnection("127.0.0.1", srv.server_port, timeout=10)
    c.request("POST", path, headers={"Authorization": f"Bearer {token}", "Content-Length": "0"})
    r = c.getresponse()
    return r.status, json.loads(r.read())


conf.chmod(0o644)
assert post("/show?camera=door")[0] == 500, "a config others can read"
conf.chmod(0o600)
assert post("/show?camera=door", "wrong")[0] == 401
assert post("/show?camera=none")[0] == 404
assert post("/show?camera=door") == (200, {"ok": True})
assert post("/show?camera=door") == (200, {"ok": True}), "rung again: the same stream goes on"
hv.Handler.show.join(10)
assert not hv.Handler.show.is_alive() and len(got) == 8, f"closed on the remote: {len(got)}"
chunks = [[int(p[:3]) for p in j.split(b"\0\0\1\0")[1:]] for j in got]
assert all(c == list(range(c[0], c[0] + len(c))) and len(j) > 5000 * len(c) for c, j in zip(chunks, got)), chunks
assert chunks[0][0] == 0 and chunks[1][0] == chunks[0][-1] + 1, "nothing is left out while it goes well"
assert got[3].startswith(b"\0\0\1\xb3") and chunks[3][0] % 10 == 0, "after a fault: a new start"
numbers = [c[0] for c in chunks]
(tmp / "h264").write_bytes(b"stream")
assert "-nostdin" not in hv.ffmpeg_command({"command": ["x"]}) and "h264" in hv.ffmpeg_command({"command": ["x"]})
got.clear()
with_keys = True
pad = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
pad.bind(str(tmp / "pad"))
pad.settimeout(2)
assert post("/show?camera=ps5&seconds=20") == (200, {"ok": True})
show = hv.Handler.show
show.join(10)
assert len(got) == 8 and show.source.returncode is not None, "a program's picture, and the program ended"
want = ["cross down", "cross up", "cross down", "cross up", "up down", "up up"]
buttons = [pad.recv(64).decode() for _ in want]
assert buttons == want and not (tmp / "keys").exists(), buttons
A, B = b"\0\0\1\xb3s\0\0\1\xb8g\0\0\1\0p\0\0\1\1slice", b"\0\0\1\0q\0\0\1\1slice"
assert hv.split_pictures(b"ab" + A + B) == ([A], B) and hv.split_pictures(b"ab\0\0") == ([], b"b\0\0")
s = object.__new__(hv.Show)
s.new, s.fps, s.shown = threading.Condition(), 15, 0
s.waiting = [b"\0\0\1\xb3" + b"x" * hv.PICTURE_MAX, B, A]
assert s.take(False) is None and s.take(True) == A, "a picture too large for a transfer is dropped, and the video starts anew"
print("harmony_video: ok, pictures", numbers)
