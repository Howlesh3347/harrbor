#!/usr/bin/env python3
"""Setup wizard (kit 2.27): the Server Kit's installers as a page in your browser instead of questions in a terminal.

Harrbor Setup.exe (setup-windows/) copies the kit to a new server over SSH and runs
    bash setup.sh wizard --port 8799 --key <one-time key>
in the same SSH session, with the port forwarded to your PC; then it opens http://127.0.0.1:8799/?k=<key>.

The wizard only listens on the server's own 127.0.0.1, so it is reachable only through that SSH window, and every
request needs the one-time key (a cookie after the first visit). It changes nothing itself: it calls setup.sh
(settings-json / settings-set / cloudflare-token-set / modules --json / install <modules>), the same code the
terminal installers use. Your Umbrel password goes to the account step in its environment, never to disk or the log.
"""
import hmac
import json
import os
import re
import subprocess
import sys
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

VERSION = "2.37.3"
KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SETUP = os.environ.get("WIZARD_SETUP") or os.path.join(KIT, "setup.sh")      # tests point this at a fake
PAGE = os.path.join(KIT, "wizard", "index.html")
LOG_MAX = 2 * 1024 * 1024
ID_RE = re.compile(r"^[a-z0-9_]{1,40}$")
SETTING_KEYS = {"SERVER_IP", "DASH_DOMAIN", "CLOUD_DOMAIN", "OFFICE_HOST", "TUNNEL_NAME", "NC_PORT", "OO_PORT",
                "STUDIO_PORT", "ROUTER_PORT", "EDGE_WORKER", "ORIGIN_MODE"}


def setup(*args, stdin=None, env=None, timeout=120):
    """Run setup.sh with arguments; (exit code, output)."""
    e = dict(os.environ, SERVER_KIT_WIZARD="1")
    e.update(env or {})
    p = subprocess.run(["bash", SETUP] + list(args), input=stdin, capture_output=True, text=True, timeout=timeout,
                       env=e, stdin=None if stdin is not None else subprocess.DEVNULL)
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def last_json(text):
    """The JSON object setup.sh printed (possibly over several lines, after notes)."""
    i = text.find("{")
    while i >= 0:
        try:
            return json.JSONDecoder().raw_decode(text[i:])[0]
        except ValueError:
            i = text.find("{", i + 1)
    return None


class Job:
    """The one install that can run at a time: its log and how it ended."""
    def __init__(self):
        self.lock = threading.Lock()
        self.log = ""
        self.running = False
        self.rc = None
        self.modules = []
        self.started = 0
        self.current = ""

    def add(self, text):
        with self.lock:
            self.log = (self.log + text)[-LOG_MAX:]
            for m in re.finditer(r"=== (.+?) ===", text):
                self.current = m.group(1)

    def start(self, modules, env):
        with self.lock:
            if self.running:
                return False
            self.running, self.rc, self.log, self.modules, self.started, self.current = True, None, "", list(modules), time.time(), ""
        threading.Thread(target=self._run, args=(modules, env), daemon=True).start()
        return True

    def _run(self, modules, env):
        e = dict(os.environ, SERVER_KIT_WIZARD="1")
        e.update(env)
        rc = 1
        try:
            p = subprocess.Popen(["bash", SETUP, "install"] + list(modules), stdin=subprocess.DEVNULL,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=e, text=True, bufsize=1)
            for line in p.stdout:
                self.add(line)
            rc = p.wait()
        except Exception as ex:      # never leave the page waiting forever
            self.add("\nThe installer could not run: %s\n" % ex)
        finally:
            env.clear()               # the password is not kept
            with self.lock:
                self.running, self.rc = False, rc

    def view(self, start=0):
        with self.lock:
            start = max(0, min(int(start), len(self.log)))
            return {"running": self.running, "rc": self.rc, "modules": self.modules, "started": self.started,
                    "current": self.current, "log": self.log[start:], "next": len(self.log)}


JOB = Job()


def state():
    rc, out = setup("settings-json")
    s = last_json(out) or {"settings": {}, "error": out[-400:]}
    rc, out = setup("modules", "--json")
    s["modules"] = (last_json(out) or {}).get("modules", [])
    s["job"] = JOB.view(len(JOB.log))       # state only, not the whole log
    s["wizard"] = VERSION
    return s


class Handler(BaseHTTPRequestHandler):
    server_version = "HarrborSetup/" + VERSION
    key = ""
    port = 0
    quit = None

    def log_message(self, fmt, *a):
        pass

    def send(self, code, obj=None, ctype="application/json", extra=()):
        body = obj if isinstance(obj, bytes) else (json.dumps(obj).encode() if ctype == "application/json" else str(obj).encode())
        self.send_response(code)
        self.send_header("Content-Type", ctype + ("; charset=utf-8" if ctype.startswith("text/") else ""))
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        for k, v in extra:
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def host_ok(self):
        """Only the forwarded address on your PC (stops other websites reaching it through your browser)."""
        h = (self.headers.get("Host") or "").lower()
        return h in ("127.0.0.1:%d" % self.port, "localhost:%d" % self.port)

    def authed(self):
        given = ""
        for part in (self.headers.get("Cookie") or "").split(";"):
            k, _, v = part.strip().partition("=")
            if k == "wz":
                given = v
        given = given or self.headers.get("X-Wizard-Key", "")
        return bool(self.key) and hmac.compare_digest(given.encode(), self.key.encode())

    def body(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n > 64 * 1024:
            return None
        try:
            return json.loads(self.rfile.read(n) or b"{}")
        except ValueError:
            return None

    def do_GET(self):
        if not self.host_ok():
            return self.send(421, {"error": "wrong address"})
        u = urllib.parse.urlsplit(self.path)
        q = urllib.parse.parse_qs(u.query)
        if u.path == "/" and q.get("k"):
            if hmac.compare_digest(q["k"][0].encode(), self.key.encode()):     # first visit: the key becomes a cookie
                return self.send(303, b"", "text/plain", [("Location", "/"),
                                 ("Set-Cookie", "wz=%s; HttpOnly; SameSite=Strict; Path=/" % self.key)])
            return self.send(403, "This link has expired. Start Harrbor Setup again.", "text/plain")
        if not self.authed():
            return self.send(403, "Open the wizard from Harrbor Setup (the link it opens has the key).", "text/plain")
        if u.path == "/":
            try:
                page = open(PAGE, "rb").read()
            except OSError:
                return self.send(500, "wizard/index.html is missing from the kit", "text/plain")
            if os.environ.get("WIZARD_TEST_JS"):      # rtest/test_wizard.py only: its page test runs inside the page
                page = page.replace(b"</body>", b'<script src="/__test.js"></script></body>')
            return self.send(200, page, "text/html")
        if u.path == "/__test.js" and os.environ.get("WIZARD_TEST_JS"):
            return self.send(200, open(os.environ["WIZARD_TEST_JS"], "rb").read(), "text/javascript")
        if u.path == "/api/state":
            return self.send(200, state())
        if u.path == "/api/job":
            return self.send(200, JOB.view((q.get("from") or ["0"])[0]))
        self.send(404, {"error": "not found"})

    def do_POST(self):
        if not self.host_ok():
            return self.send(421, {"error": "wrong address"})
        if not self.authed():
            return self.send(403, {"error": "no key"})
        if (self.headers.get("Content-Type") or "").split(";")[0].strip() != "application/json":
            return self.send(415, {"error": "send JSON"})          # no form posts from other sites
        path = urllib.parse.urlsplit(self.path).path
        j = self.body()
        if j is None:
            return self.send(400, {"error": "bad request"})
        if path == "/api/settings":
            if JOB.running:
                return self.send(409, {"error": "an install is running"})
            pairs = []
            for k, v in j.items():
                if k not in SETTING_KEYS or not isinstance(v, (str, int)):
                    return self.send(400, {"error": "unknown setting", "bad": [k]})
                pairs.append("%s=%s" % (k, v))
            rc, out = setup("settings-set", *pairs)
            if "SAVED" in out:
                return self.send(200, state())
            bad = out.split("BAD", 1)[1].split() if "BAD" in out else []
            return self.send(400, {"error": "check these", "bad": bad})
        if path == "/api/cloudflare-token":
            t = j.get("token")
            if not isinstance(t, str) or not t.strip():
                return self.send(400, {"error": "paste the token"})
            rc, out = setup("cloudflare-token-set", stdin=t, timeout=60)
            if "SAVED" in out:
                return self.send(200, {"ok": True})
            return self.send(400, {"error": "Cloudflare did not accept that token. Check it has the permissions in the guide."})
        if path == "/api/install":
            mods = j.get("modules")
            if not isinstance(mods, list) or not mods or not all(isinstance(m, str) and ID_RE.match(m) for m in mods):
                return self.send(400, {"error": "choose at least one module"})
            known = {m["id"] for m in state()["modules"]}
            unknown = [m for m in mods if m not in known]
            if unknown:
                return self.send(400, {"error": "unknown modules", "bad": unknown})
            env = {}
            name, pw = j.get("umbrel_name"), j.get("umbrel_password")
            if pw:
                if not isinstance(pw, str) or len(pw) < 6:
                    return self.send(400, {"error": "The Umbrel password needs at least 6 characters.", "bad": ["umbrel_password"]})
                env["UMBREL_PASSWORD"] = pw
                env["UMBREL_NAME"] = (name if isinstance(name, str) and name.strip() else "Umbrel").strip()[:40]
            if not JOB.start(mods, env):
                return self.send(409, {"error": "an install is already running"})
            return self.send(200, JOB.view(0))
        if path == "/api/finish":
            if JOB.running:
                return self.send(409, {"error": "an install is running"})
            self.send(200, {"ok": True})
            threading.Thread(target=self.quit, daemon=True).start()
            return
        self.send(404, {"error": "not found"})


def main(argv):
    port, key = 8799, os.environ.get("WIZARD_KEY", "")
    a = list(argv)
    while a:
        x = a.pop(0)
        if x == "--port" and a:
            port = int(a.pop(0))
        elif x == "--key" and a:
            key = a.pop(0)
    if len(key) < 16 or not re.match(r"^[A-Za-z0-9_-]+$", key):
        print("wizard: needs --key with at least 16 letters/digits (Harrbor Setup makes one)", file=sys.stderr)
        return 2
    Handler.key, Handler.port = key, port
    srv = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    Handler.quit = srv.shutdown
    print("Setup wizard %s on 127.0.0.1:%d (open it from Harrbor Setup on your PC)" % (VERSION, port), flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass
    print("Setup wizard closed.", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
