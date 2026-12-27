"""Harrbor's server as far as the share sheet needs it, for android_page.sh.

`share_server.py picture FILE` makes the picture that is shared.
"""

import json
import os
import random
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ASKED, GOT = "/tmp/share_asked", "/tmp/share_got.png"


class Server(BaseHTTPRequestHandler):
    def answer(self, status, body):
        raw = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        if self.path != "/api/v1/share":
            return self.answer(404, {})
        self.answer(200, {
            "ready": True,
            "problem": "",
            "choices": [{"id": "save", "title": "Save", "about": ""}, {"id": "upscale", "title": "Upscale", "about": ""}],
            "albums": [{"id": "a1", "name": "Trips"}],
        })
        open(ASKED, "w").close()

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        if self.path.startswith("/api/v1/share/pictures?") and "mode=save" in self.path:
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
