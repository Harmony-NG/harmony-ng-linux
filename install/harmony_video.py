#!/usr/bin/env python3
"""Shows a camera on a Harmony screen remote: ffmpeg reads it (RTSP, MJPEG, or a Home Assistant
camera's stream) and makes MPEG-1 video of it, and hub_rf sends the pictures that are ready over the
radio, as soon as the remote has the ones before. Picture only, no sound.

    harmony_video.py serve                      the service: POST /show?camera=NAME, POST /stop
    harmony_video.py show NAME [SECONDS]        ask the running service (a doorbell script)

Configuration, /etc/harmony-video.json (mode 0600: it holds the cameras' passwords, which stay on this
machine):

    { "token": "a long random text",            optional: without it only this machine may ask
      "cameras": { "door": { "url": "rtsp://user:password@192.168.1.20/stream1",
                             "slot": 1,         the remote, 1 to 6
                             "seconds": 60,     how long a request shows it
                             "rotate": false,   true: lying on its side, over the whole screen
                             "fps": 15,         (a "command": always 15)
                             "kbit": 250 } } }  per second: more makes the remote fall behind

In place of "url", "command": ["program", "argument"] runs a program that writes H.264 on its standard
output, such as remote-play/remote_play stream (PS5 Remote Play). "keys": {"Select": "cross"} then gives
that program the remote's keys while the picture shows, as datagrams "cross down" and "cross up" on the
socket "key_socket". Keys that are not listed act as always; Back closes the picture.

A doorbell in Home Assistant: a rest_command with POST http://BOX:8095/show?camera=door and the header
"Authorization: Bearer TOKEN".
"""
import hmac
import http.client
import http.server
import json
import os
import re
import socket
import subprocess
import sys
import threading
import time
import urllib.parse

CONFIG = os.environ.get("HARMONY_VIDEO_CONFIG", "/etc/harmony-video.json")
PORT = int(os.environ.get("HARMONY_VIDEO_PORT", "8095"))
RF_API = ("127.0.0.1", int(os.environ.get("HARMONY_RF_PORT", "8092")))
PICTURE = os.environ.get("HARMONY_VIDEO_PICTURE", "/tmp/rf_picture.jpg")  # RF_PICTURE_FILE in hub_rf
KEYS = os.environ.get("HARMONY_VIDEO_KEYS", "/tmp/rf_picture_keys.sock")  # RF_PICTURE_KEYS_SOCK in hub_rf
PICTURE_MAX = 64 * 1024
START = re.compile(rb"\x00\x00\x01[\x00\xb3\xb8]")  # a picture, a sequence (a new start), a group of pictures
ERRORS_MAX = 5
# Matches transpose=1 (90 deg clockwise for sideways 9:16 screen): right becomes up, up becomes left, etc.
ROTATE_KEYS = {
    "up": "left", "down": "right", "left": "down", "right": "up",
    "lstick_up": "lstick_left", "lstick_down": "lstick_right", "lstick_left": "lstick_down", "lstick_right": "lstick_up",
}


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
    fps = min(25, max(1, int(cam.get("fps", 15))))
    # MPEG-1 knows no rates below 24: the pictures are labelled as 25 per second, and so is the bit rate
    kbit = min(1000, max(50, int(cam.get("kbit", 250)))) * 25 // fps
    # A raw H.264 pipe (e.g. PS5 Remote Play) has no timestamps: nobuffer and the fps filter drop every
    # frame. Use low_delay + single-threaded decode, frame-index decimation to 15 fps, and intra-only
    # MPEG-1 (-g 1 -q:v 6) so frames stay crisp with zero P-frame ghosting over RF.
    if url == "-":
        return ["ffmpeg", "-loglevel", "error", "-flags", "low_delay", "-threads", "1", *options, "-i", url,
                "-an", "-vf", f"select=not(mod(n\\,2)),{size}:force_divisible_by=2,setpts=N/25/TB", "-r", "25", "-pix_fmt", "yuv420p",
                "-c:v", "mpeg1video", "-bf", "0", "-g", "1", "-q:v", "6",
                "-flush_packets", "1", "-f", "mpeg1video", "-"]
    return ["ffmpeg", "-nostdin", "-loglevel", "error", "-fflags", "nobuffer", "-flags", "low_delay", *options, "-i", url,
            "-an", "-vf", f"fps={fps},{size}:force_divisible_by=2,setpts=N/25/TB", "-r", "25", "-pix_fmt", "yuv420p",
            "-c:v", "mpeg1video", "-bf", "0", "-g", str(2 * fps), "-b:v", f"{kbit}k", "-maxrate", f"{kbit * 3 // 2}k",
            "-bufsize", f"{kbit // 2}k", "-flush_packets", "1", "-f", "mpeg1video", "-"]


def split_pictures(data):
    """(whole pictures, rest) of an MPEG-1 video stream. A picture goes from its header, with the sequence
    and group headers before it, to the next picture's; only that one shows that it is whole."""
    out = []
    start = None
    header = False  # past the picture header
    for m in START.finditer(data):
        if start is None:
            start = m.start()
        elif header:
            out.append(data[start:m.start()])
            start, header = m.start(), False
        header |= m[0][3] == 0
    return out, data[-3:] if start is None else data[start:]


def send_picture(data, slot, keys=()):
    """(shown, closed by the user, error)"""
    tmp = PICTURE + ".new"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(data)
    os.replace(tmp, PICTURE)
    c = http.client.HTTPConnection(*RF_API, timeout=60)
    try:
        c.request("POST", f"/api/rf/picture?slot={slot}" + (f"&keys={','.join(keys)}" if keys else ""), headers={"Content-Length": "0"})
        r = json.loads(c.getresponse().read() or b"{}")
        return bool(r.get("ok")), bool(r.get("closed")), r.get("error", "")
    finally:
        c.close()


class Keys(threading.Thread):
    """The remote's keys for the program that makes the picture. One is down at a time: a release that got
    lost on the radio comes with the next press, or with the end."""

    def __init__(self, cam):
        super().__init__(daemon=True)
        raw_keys = cam["keys"]
        rotate = cam.get("rotate") and cam.get("rotate_keys", True)
        self.names = {k: ROTATE_KEYS.get(v, v) for k, v in raw_keys.items()} if rotate else raw_keys
        self.to, self.slot = cam["key_socket"], str(cam.get("slot", 1))
        self.down = None
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        if os.path.lexists(KEYS):
            os.unlink(KEYS)
        old = os.umask(0o077)
        try:
            self.sock.bind(KEYS)
        finally:
            os.umask(old)

    def send(self, button, how):
        try:
            self.sock.sendto(f"{button} {how}".encode(), socket.MSG_DONTWAIT, self.to)
        except OSError:
            pass  # the program is not ready yet

    def release(self):
        if self.down:
            self.send(self.down, "up")
            self.down = None

    def run(self):
        while data := self.sock.recv(128):
            slot, name, action = (data.decode(errors="replace").split() + ["", "", ""])[:3]
            if slot != self.slot or name not in self.names:
                continue
            self.release()
            if action == "press":
                self.down = self.names[name]
                self.send(self.down, "down")

    def stop(self):
        me = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        try:
            me.sendto(b"", KEYS)  # ends run()
        except OSError:
            pass
        me.close()
        self.join(5)
        self.release()
        self.sock.close()
        if os.path.lexists(KEYS):
            os.unlink(KEYS)


class Show(threading.Thread):
    """One camera on one remote until its time is over, the user closes it, or stop()"""

    def __init__(self, name, cam, seconds):
        super().__init__(daemon=True)
        self.name, self.cam = name, cam
        self.end = time.monotonic() + seconds
        self.waiting = []
        self.fps = 15 if "command" in cam else int(cam.get("fps", 15))
        self.new = threading.Condition()
        self.shown = 0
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
            pictures, rest = split_pictures(rest + data)
            if pictures:
                with self.new:
                    self.waiting += pictures
                    self.new.notify()
        self.stop()

    def take(self, restart):
        """The pictures that wait, as many as fit one transfer. They build on each other: after a fault
        (restart), and when they are a second behind, it goes on with one that starts the video anew. None:
        one that fits no transfer was dropped, so the next one has to start anew."""
        with self.new:
            if not self.waiting:
                self.new.wait(1)
            if restart or len(self.waiting) > self.fps:
                starts = [i for i, p in enumerate(self.waiting) if p[3] == 0xB3]
                if starts or restart:
                    self.waiting = self.waiting[starts[-1]:] if starts else []
            if self.waiting and len(self.waiting[0]) > PICTURE_MAX:
                del self.waiting[0]
                return None
            data = b""
            while self.waiting and len(data) + len(self.waiting[0]) <= PICTURE_MAX:
                data += self.waiting.pop(0)
                self.shown += 1
            return data

    def run(self):
        threading.Thread(target=self.read, daemon=True).start()
        errors = 0
        restart = True
        keys = None
        t0 = time.monotonic()
        try:
            if self.cam.get("keys"):
                keys = Keys(self.cam)
                keys.start()
            while time.monotonic() < self.end and errors < ERRORS_MAX:
                data = self.take(restart)
                if not data:
                    restart |= data is None
                    continue
                try:
                    ok, closed, error = send_picture(data, int(self.cam.get("slot", 1)), self.cam.get("keys", ()))
                except (OSError, ValueError) as e:
                    ok, closed, error = False, False, str(e)
                if closed:
                    print(f"{self.name}: closed on the remote", flush=True)
                    break
                restart = not ok
                errors = 0 if ok else errors + 1
                if not ok:
                    print(f"{self.name}: {error}", flush=True)
                    time.sleep(0.5)
        finally:
            if keys:
                keys.stop()
            self.ffmpeg.kill()
            self.ffmpeg.wait()
            if self.source:
                self.source.terminate()
                try:
                    self.source.wait(5)
                except subprocess.TimeoutExpired:
                    self.source.kill()
                    self.source.wait()
            print(f"{self.name}: {self.shown} pictures in {time.monotonic() - t0:.0f} s", flush=True)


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
