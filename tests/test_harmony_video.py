#!/usr/bin/env python3
"""harmony_video.py with a fake ffmpeg and a fake hub_rf: pictures arrive whole and one at a time, old
ones are dropped, closing on the remote ends the stream, the token is needed, the file must be private."""
import http.client
import http.server
import json
import os
import pathlib
import sys
import tempfile
import threading
import time

tmp = pathlib.Path(tempfile.mkdtemp())
got = []


class Rf(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        assert self.path == "/api/rf/picture?slot=2", self.path
        got.append((tmp / "p.jpg").read_bytes())
        time.sleep(0.05)
        closed = len(got) >= 8
        body = json.dumps({"ok": not closed, "closed": closed, "error": ""}).encode()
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
    j = b"\\xff\\xd8" + str(i).encode() + b"x" * 5000 + b"\\xff\\xd9"
    sys.stdout.buffer.write(j[:3000]); sys.stdout.flush()
    sys.stdout.buffer.write(j[3000:]); sys.stdout.flush()
    time.sleep(0.01)
""")
(tmp / "ffmpeg").chmod(0o755)
conf = tmp / "conf.json"
conf.write_text(json.dumps({"token": "t", "cameras": {"door": {"url": "rtsp://x", "slot": 2, "seconds": 20},
                                                        "ps5": {"command": ["cat", str(tmp / "h264")], "slot": 2}}}))
os.environ.update(PATH=f"{tmp}:{os.environ['PATH']}", HARMONY_VIDEO_CONFIG=str(conf), HARMONY_RF_PORT=str(rf.server_port),
                  HARMONY_VIDEO_PICTURE=str(tmp / "p.jpg"))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "src"))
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
numbers = [int(j[2:-2].rstrip(b"x")) for j in got]
assert all(len(j) > 5000 for j in got) and numbers == sorted(set(numbers)) and numbers[-1] > 16, numbers
(tmp / "h264").write_bytes(b"stream")
assert "-nostdin" not in hv.ffmpeg_command({"command": ["x"]}) and "h264" in hv.ffmpeg_command({"command": ["x"]})
got.clear()
assert post("/show?camera=ps5&seconds=20") == (200, {"ok": True})
show = hv.Handler.show
show.join(10)
assert len(got) == 8 and show.source.returncode is not None, "a program's picture, and the program ended"
assert hv.split_jpegs(b"ab\xff\xd8c\xff\xd9\xff\xd8d") == ([b"\xff\xd8c\xff\xd9"], b"\xff\xd8d")
print("harmony_video: ok, pictures", numbers)
