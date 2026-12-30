"""Harrbor's server as far as the share sheet needs it, for android_page.sh.

`share_server.py picture FILE` makes the picture that is shared.
"""

import hashlib
import json
import os
import random
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

APK = b"not really an app" * 5000
ASKED, GOT, DIRECT = "/tmp/share_asked", "/tmp/share_got.png", "/tmp/share_direct"


class Server(BaseHTTPRequestHandler):
    def answer(self, status, body):
        raw = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    pictures = 0
    updating = 0

    def file(self, body):
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/health":
            return self.answer(200, {"ok": True, "status": "ok", "version": "1", "db_ok": True})
        if path == "/api/v1/apps":
            return self.answer(200, {"apps": [{"urn": "notes:shop", "name": "Notes", "status": "running", "url": "", "update": "2.0"}]})
        if path == "/api/v1/notices":
            return self.answer(200, {"notices": []})
        if path == "/api/v1/news/pictures":
            followed = "ids=1&" in self.path + "&"
            Server.pictures += followed
            left = {"waiting": 99, "gigapixel": 4, "still": 20000, "hours": 3, "paused": False}
            return self.answer(200, {"now": 1000.5, "left": left, "pictures": [
                {"id": 1, "state": "queued" if Server.pictures < 3 else "finished", "mode": "save", "name": "a.png", "album": "Trips"},
            ] if followed else []})
        if path == "/api/v1/news/pictures/1/preview":
            with open("/tmp/harrbor_share.png", "rb") as f:
                return self.file(f.read())
        if path == "/api/v1/news/updates":
            return self.answer(200, {
                "harrbor": {"version": "99.0.0", "url": "http://10.0.2.2:8099/new.apk", "sha256": hashlib.sha256(APK).hexdigest()},
                "apps": [{"urn": "notes:shop", "name": "Notes", "version": "2.0"}],
            })
        if path == "/new.apk":
            return self.file(APK)
        if path == "/api/v1/apps/operations/op1":
            Server.updating += 1
            return self.answer(200, {"status": "running" if Server.updating < 3 else "succeeded"})
        if path != "/api/v1/share":
            return self.answer(404, {})
        self.answer(200, {
            "ready": True,
            "problem": "",
            "choices": [{"id": "save", "title": "Save", "about": ""}, {"id": "upscale", "title": "Upscale", "about": ""}],
            "direct": {"choice": "save", "album": "last"} if os.path.exists(DIRECT) else None,
            "albums": [{"id": "a1", "name": "Trips"}],
        })
        open(ASKED, "w").close()

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path == "/api/v1/apps/notes:shop/update":
            return self.answer(200, {"operation": "op1"})
        if self.path.startswith("/api/v1/share/pictures?") and "mode=save&album=a1" in self.path:
            with open(GOT + ".part", "wb") as f:
                f.write(body)
            os.replace(GOT + ".part", GOT)
        self.answer(201, {"job": 1})

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    if sys.argv[1:2] == ["picture"]:
        from PIL import Image

        picture = Image.new("RGB", (64, 64))
        picture.putdata([tuple(random.randrange(256) for _ in range(3)) for _ in range(4096)])
        picture.save(sys.argv[2])
    else:
        for old in (ASKED, GOT):
            if os.path.exists(old):
                os.remove(old)
        ThreadingHTTPServer(("0.0.0.0", 8099), Server).serve_forever()
