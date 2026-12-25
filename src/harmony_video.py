#!/usr/bin/env python3
"""Shows a camera on a Harmony screen remote: ffmpeg reads it (RTSP, MJPEG, or a Home Assistant
camera's stream), and hub_rf sends one JPEG after the other over the radio, each as soon as the remote
shows the one before. Picture only, no sound.

    harmony_video.py serve                      the service: POST /show?camera=NAME, POST /stop
    harmony_video.py show NAME [SECONDS]        ask the running service (a doorbell script)

Configuration, /etc/harmony-video.json (mode 0600: it holds the cameras' passwords, which stay on this
machine):

    { "token": "a long random text",            optional: without it only this machine may ask
      "cameras": { "door": { "url": "rtsp://user:password@192.168.1.20/stream1",
                             "slot": 1,         the remote, 1 to 6
                             "seconds": 60,     how long a request shows it
                             "rotate": false,   true: lying on its side, over the whole screen
                             "quality": 12 } } }  2 (best) to 31 (smallest)

In place of "url", "command": ["program", "argument"] runs a program that writes H.264 on its standard
output, such as remote-play/remote_play stream (PS5 Remote Play).

A doorbell in Home Assistant: a rest_command with POST http://BOX:8095/show?camera=door and the header
"Authorization: Bearer TOKEN".
"""
import hmac
import http.client
import http.server
import json
import os
import subprocess
import sys
import threading
import time
import urllib.parse

CONFIG = os.environ.get("HARMONY_VIDEO_CONFIG", "/etc/harmony-video.json")
PORT = int(os.environ.get("HARMONY_VIDEO_PORT", "8095"))
RF_API = ("127.0.0.1", int(os.environ.get("HARMONY_RF_PORT", "8092")))
PICTURE = os.environ.get("HARMONY_VIDEO_PICTURE", "/tmp/rf_picture.jpg")  # RF_PICTURE_FILE in hub_rf
PICTURE_MAX = 64 * 1024
ERRORS_MAX = 5


def config():
    st = os.stat(CONFIG)
    if st.st_mode & 0o077:
        raise ValueError(f"{CONFIG} is readable by others: chmod 600 it")
    with open(CONFIG, encoding="utf-8") as f:
        return json.load(f)


def ffmpeg_command(cam):
    size = ("transpose=1,scale=240:320" if cam.get("rotate") else "scale=240:320") + ":force_original_aspect_ratio=decrease"
    url = "-" if "command" in cam else cam["url"]
    options = ["-f", "h264"] if url == "-" else ["-rtsp_transport", "tcp"] if url.startswith("rtsp") else []
    quality = str(min(31, max(2, int(cam.get("quality", 12)))))
    return ["ffmpeg", *([] if url == "-" else ["-nostdin"]), "-loglevel", "error", "-fflags", "nobuffer", "-flags", "low_delay", *options, "-i", url,
            "-an", "-vf", f"fps=15,{size}", "-pix_fmt", "yuvj420p", "-q:v", quality, "-f", "mjpeg", "-"]


def split_jpegs(data):
    """(complete pictures, rest) of an MJPEG byte stream"""
    out = []
    while True:
        a = data.find(b"\xff\xd8")
        if a < 0:
            return out, data[-1:]
        b = data.find(b"\xff\xd9", a + 2)
        if b < 0:
            return out, data[a:]
        out.append(data[a:b + 2])
        data = data[b + 2:]


def send_picture(jpeg, slot):
    """(shown, closed by the user, error)"""
    tmp = PICTURE + ".new"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(jpeg)
    os.replace(tmp, PICTURE)
    c = http.client.HTTPConnection(*RF_API, timeout=60)
    try:
        c.request("POST", f"/api/rf/picture?slot={slot}", headers={"Content-Length": "0"})
        r = json.loads(c.getresponse().read() or b"{}")
        return bool(r.get("ok")), bool(r.get("closed")), r.get("error", "")
    finally:
        c.close()


class Show(threading.Thread):
    """One camera on one remote until its time is over, the user closes it, or stop()"""

    def __init__(self, name, cam, seconds):
        super().__init__(daemon=True)
        self.name, self.cam = name, cam
        self.end = time.monotonic() + seconds
        self.latest = None
        self.new = threading.Condition()
        self.source = subprocess.Popen(cam["command"], stdout=subprocess.PIPE) if "command" in cam else None
        stdin = self.source.stdout if self.source else subprocess.DEVNULL
        self.ffmpeg = subprocess.Popen(ffmpeg_command(cam), stdin=stdin, stdout=subprocess.PIPE)
        if self.source:
            self.source.stdout.close()  # ffmpeg's now: the program gets EPIPE when ffmpeg ends

    def stop(self):
        self.end = 0
        with self.new:
            self.new.notify()

    def read(self):
        rest = b""
        while data := self.ffmpeg.stdout.read1(65536):
            pictures, rest = split_jpegs(rest + data)
            if pictures:
                with self.new:
                    self.latest = pictures[-1]  # older ones are dropped: the radio is slower
                    self.new.notify()
        self.stop()

    def run(self):
        threading.Thread(target=self.read, daemon=True).start()
        shown = errors = 0
        t0 = time.monotonic()
        try:
            while time.monotonic() < self.end and errors < ERRORS_MAX:
                with self.new:
                    if not self.latest:
                        self.new.wait(1)
                    jpeg, self.latest = self.latest, None
                if not jpeg or len(jpeg) > PICTURE_MAX:
                    continue
                try:
                    ok, closed, error = send_picture(jpeg, int(self.cam.get("slot", 1)))
                except (OSError, ValueError) as e:
                    ok, closed, error = False, False, str(e)
                if closed:
                    print(f"{self.name}: closed on the remote", flush=True)
                    break
                shown += ok
                errors = 0 if ok else errors + 1
                if not ok:
                    print(f"{self.name}: {error}", flush=True)
                    time.sleep(0.5)
        finally:
            self.ffmpeg.kill()
            self.ffmpeg.wait()
            if self.source:
                self.source.terminate()
                try:
                    self.source.wait(5)
                except subprocess.TimeoutExpired:
                    self.source.kill()
                    self.source.wait()
            print(f"{self.name}: {shown} pictures in {time.monotonic() - t0:.0f} s", flush=True)


class Handler(http.server.BaseHTTPRequestHandler):
    show = None
    lock = threading.Lock()

    def answer(self, code, **body):
        data = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        url = urllib.parse.urlsplit(self.path)
        query = dict(urllib.parse.parse_qsl(url.query))
        try:
            conf = config()
            token = conf.get("token")
            if token and not hmac.compare_digest(self.headers.get("Authorization", "").encode(), f"Bearer {token}".encode()):
                return self.answer(401, error="token")
            if url.path not in ("/show", "/stop"):
                return self.answer(404, error="POST /show?camera=NAME or /stop")
            cam = conf.get("cameras", {}).get(query.get("camera", ""))
            if url.path == "/show" and not cam:
                return self.answer(404, error="no such camera")
            seconds = min(3600.0, float(query.get("seconds") or (cam or {}).get("seconds", 60)))
            with Handler.lock:
                old = Handler.show
                if url.path == "/show" and old and old.is_alive() and old.cam == cam and old.end:
                    old.end = max(old.end, time.monotonic() + seconds)  # rung again
                    return self.answer(200, ok=True)
                if old:
                    old.stop()
                    old.join(20)
                Handler.show = None
                if url.path == "/show":
                    Handler.show = Show(query["camera"], cam, seconds)
                    Handler.show.start()
            return self.answer(200, ok=True)
        except (OSError, ValueError, KeyError) as e:
            print(f"request failed: {e}", flush=True)
            return self.answer(500, error="see the service's log")

    def log_message(self, *args):
        pass


def main():
    if sys.argv[1:] == ["serve"]:
        host = "0.0.0.0" if config().get("token") else "127.0.0.1"
        http.server.ThreadingHTTPServer((host, PORT), Handler).serve_forever()
    elif len(sys.argv) in (3, 4) and sys.argv[1] == "show":
        query = {"camera": sys.argv[2], **({"seconds": sys.argv[3]} if len(sys.argv) == 4 else {})}
        c = http.client.HTTPConnection("127.0.0.1", PORT, timeout=30)
        token = config().get("token")
        c.request("POST", "/show?" + urllib.parse.urlencode(query),
                  headers={"Content-Length": "0", **({"Authorization": f"Bearer {token}"} if token else {})})
        r = c.getresponse()
        print(r.read().decode())
        sys.exit(0 if r.status == 200 else 1)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
