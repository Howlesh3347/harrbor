#!/usr/bin/env python3
"""Umbrel Studio app router.

Gives every Umbrel app its own address under the dashboard's domain, with nothing to set up per app:

    https://immich.harrbor.com/   ->  the Immich app
    https://<app id>.<dashboard domain>/ ->  that app

Cloudflare sends *.<dashboard domain> down the tunnel to this service (one wildcard route). The
service looks at which app the address names, finds that app on the server (it asks Docker, so
apps installed later work at once) and passes the request on, websockets included.

Logins
  * Apps that have their own login (Umbrel marks them with PROXY_AUTH_ADD=false, e.g. Immich,
    Nextcloud) are passed straight through, so their phone apps keep working.
  * Apps that rely on Umbrel's login (e.g. the Cloudflare Tunnel app) are only opened for someone
    logged in to the dashboard: the browser is sent to <dashboard>/studio/app-login, which checks the
    Umbrel login and hands back a short-lived signed ticket; the router turns that into a cookie for
    that app's address (valid 7 days). Paths Umbrel lists in PROXY_AUTH_WHITELIST skip the check and
    paths in PROXY_AUTH_BLACKLIST always need it, as in Umbrel's own app proxy.

Connections from Cloudflare are kept open between requests (keep-alive): with Cloudflare connecting to this
server directly, every new connection would cost a round trip to wherever the visitor's Cloudflare server is.
Each request on such a connection is still checked on its own (login, cookie), and goes upstream on a fresh
local connection with "Connection: close", so the apps never see two users' requests on one connection.
"""
import asyncio
import base64
import fnmatch
import hashlib
import hmac
import json
import os
import re
import secrets
import subprocess
import sys
import threading
import time
import urllib.parse

try:     # kit 2.26: Supercharge (root tools in Umbrel's MCP, root shell in Umbrel's Terminal)
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import supercharge
except Exception as e:      # never let it stop the router
    print("supercharge not loaded:", repr(e), file=sys.stderr, flush=True)
    supercharge = None

HOME = os.environ.get("STUDIO_HOME", os.path.dirname(os.path.abspath(__file__)))
PORT = int(os.environ.get("ROUTER_PORT", "8791"))
SECRET_FILE = os.path.join(HOME, "data", "router-secret")
COOKIE = "umbrel_studio_app"
COOKIE_DAYS = 7
TICKET_SECONDS = 120
AUTH_PATH = "/__studio_auth"
HEALTH_PATH = "/__studio_router_health"
APPS_PATH = "/__studio_router_apps"
HELPER_PATH = "/__studio_router/app.js"     # 2.18.17: a small helper added to app pages (see HELPER_JS)
IMMICH_EXTRAS_JS_PATH = "/__studio_router/immich-extras.js"
IMMICH_EXTRAS_CSS_PATH = "/__studio_router/immich-extras.css"
UPSCALE_PROXY_PREFIX = "/__studio_router/upscale/"
WEALTHFOLIO_EXTRAS_JS_PATH = "/__studio_router/wealthfolio-extras.js"
WEALTHFOLIO_EXTRAS_CSS_PATH = "/__studio_router/wealthfolio-extras.css"
PORTFOLIO_PROXY_PREFIX = "/__studio_router/portfolio/"
DASHBOARD_PORT = int(os.environ.get("DASHBOARD_PORT", "80"))     # Umbrel's own web interface on this server
STUDIO_PORT = int(os.environ.get("STUDIO_PORT", "8790"))         # Studio's service, for /studio/ if it arrives here
REFRESH_SECONDS = 30
VERSION = "2.38.0"
IDLE_SECONDS = 120          # how long a kept-open connection may wait for its next request
UMBREL_DATA = os.environ.get("UMBREL_DATA", "/opt/umbrel/data")
LABEL = re.compile(r"^[a-z0-9][a-z0-9-]{0,62}$")


# ------------------------------------------------------------------ signed tokens (shared with server.py)
def _secret():
    try:
        with open(SECRET_FILE, "rb") as f:
            s = f.read().strip()
            if len(s) >= 32:
                return s
    except OSError:
        pass
    os.makedirs(os.path.dirname(SECRET_FILE), exist_ok=True)
    s = secrets.token_hex(32).encode()
    fd = os.open(SECRET_FILE, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        os.write(fd, s)
    finally:
        os.close(fd)
    return s


def _b64(b):
    return base64.urlsafe_b64encode(b).decode().rstrip("=")


def _unb64(s):
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


def sign(obj):
    payload = _b64(json.dumps(obj, separators=(",", ":")).encode())
    mac = _b64(hmac.new(_secret(), payload.encode(), hashlib.sha256).digest())
    return payload + "." + mac


def verify(token, kind, host):
    """The token's content if it is ours, unexpired, of this kind and for this host; else None."""
    try:
        payload, mac = token.split(".", 1)
        good = _b64(hmac.new(_secret(), payload.encode(), hashlib.sha256).digest())
        if not hmac.compare_digest(mac, good):
            return None
        obj = json.loads(_unb64(payload))
        if obj.get("k") != kind or obj.get("h") != host or float(obj.get("exp", 0)) < time.time():
            return None
        return obj
    except Exception:
        return None


def make_ticket(host):
    return sign({"k": "t", "h": host, "exp": time.time() + TICKET_SECONDS, "n": secrets.token_hex(8)})


# ------------------------------------------------------------------ finding the apps
def _docker(args, partial=False):
    """stdout of a docker command; partial: keep the output even if docker also reports a missing name"""
    try:
        r = subprocess.run(["docker"] + args, capture_output=True, text=True, timeout=15)
        return r.stdout if (r.returncode == 0 or partial) else ""
    except Exception:
        return ""


def _inspect(names):
    if not names:
        return []
    try:
        return json.loads(_docker(["inspect"] + sorted(set(names)), partial=True) or "[]")
    except ValueError:
        return []


def _ip_of(inspected):
    nets = (inspected.get("NetworkSettings") or {}).get("Networks") or {}
    for n in nets.values():
        if n.get("IPAddress"):
            return n["IPAddress"]
    return None


def _patterns(v):
    return [p.strip() for p in (v or "").split(",") if p.strip()]


def _app_proxy_settings(app_id):
    """The app_proxy section of an app's docker-compose.yml (Umbrel 2.0 keeps the app's own address and
    its login rule there and runs the proxy inside umbreld). {} if not found."""
    path = os.path.join(UMBREL_DATA, "app-data", app_id, "docker-compose.yml")
    try:
        text = open(path, encoding="utf-8").read()
    except OSError:
        return {}
    env = None
    try:
        import yaml  # python3-yaml ships with Ubuntu's cloud images; fall back to a plain reader without it
        svc = ((yaml.safe_load(text) or {}).get("services") or {}).get("app_proxy") or {}
        env = svc.get("environment") or {}
        if isinstance(env, list):
            env = dict(str(e).split("=", 1) for e in env if "=" in str(e))
        env = {str(k): str(v) for k, v in env.items()}
    except Exception:
        env = None
    if env is None:
        env, inside, in_env = {}, False, False
        for line in text.splitlines():
            if re.match(r"^  app_proxy:\s*$", line):
                inside, in_env = True, False
                continue
            if inside and re.match(r"^  \S", line):
                break
            if inside and re.match(r"^    environment:\s*$", line):
                in_env = True
                continue
            if inside and in_env:
                if re.match(r"^    \S", line):
                    in_env = False
                    continue
                m = re.match(r"^\s+-?\s*([A-Z_]+)\s*[:=]\s*(.*?)\s*$", line)
                if m:
                    env[m.group(1)] = m.group(2).strip("'\"")
    return env


def discover():
    """{app id: {...}} for every running Umbrel app, in two docker calls.
    Umbrel 2.0: each app has an "umbrel_ingress_<id>" container publishing its port (socat to umbreld),
    and the app's address and login rule are in app-data/<id>/docker-compose.yml (app_proxy section).
    Umbrel 1.x: each app has an "<id>_app_proxy_1" container carrying the same settings in its env."""
    rows = [r.split("\t") for r in _docker(["ps", "--format", "{{.Names}}\t{{.Ports}}"]).splitlines() if r.strip()]
    port_of, kinds = {}, {}
    for r in rows:
        name, ports = r[0].strip(), (r[1] if len(r) > 1 else "")
        m = re.search(r":(\d+)->", ports)
        port_of[name] = int(m.group(1)) if m else None
        m = re.match(r"^umbrel_ingress_(.+)$", name)
        if m:
            kinds[m.group(1).lower()] = ("ingress", name)
            continue
        m = re.match(r"^(.+?)[_-]app[_-]proxy[_-]1$", name)
        if m and m.group(1).lower() not in kinds:
            kinds[m.group(1).lower()] = ("proxy", name)
    if not kinds:
        return {}
    envs = {}
    old_style = [c for k, c in kinds.values() if k == "proxy"]
    for c in _inspect(old_style):                 # Umbrel 1.x only: their settings live in the env
        envs[(c.get("Name") or "").lstrip("/")] = dict(e.split("=", 1) for e in (c.get("Config") or {}).get("Env") or [] if "=" in e)
    apps = {}
    for app_id, (kind, cname) in kinds.items():
        env = _app_proxy_settings(app_id) if kind == "ingress" else envs.get(cname, {})
        app_host = env.get("APP_HOST", "")
        if app_host.startswith("$"):             # a variable we cannot see: let Umbrel's proxy handle it
            app_host = ""
        apps[app_id] = {
            "id": app_id,
            "proxy_port": port_of.get(cname),
            "app_host": app_host,
            "app_port": int(env["APP_PORT"]) if str(env.get("APP_PORT", "")).isdigit() else None,
            "app_ip": app_host if re.match(r"^\d+\.\d+\.\d+\.\d+$", app_host) else None,
            "umbrel_login": str(env.get("PROXY_AUTH_ADD", "true")).strip().lower() != "false",
            "whitelist": _patterns(env.get("PROXY_AUTH_WHITELIST")),
            "blacklist": _patterns(env.get("PROXY_AUTH_BLACKLIST")),
        }
    wanted = [a["app_host"] for a in apps.values() if a["app_host"] and not a["app_ip"]]
    ip_by_name = {}
    for x in _inspect(wanted):                   # all app addresses in one call; missing names are skipped
        ip = _ip_of(x)
        if ip:
            ip_by_name[(x.get("Name") or "").lstrip("/")] = ip
    for a in apps.values():
        if not a["app_ip"]:
            a["app_ip"] = ip_by_name.get(a["app_host"])
    return apps


class Apps:
    """The app list. Looking it up runs docker (a second or more on a busy server), so it never happens
    inside request handling: a background thread refreshes it, and a name it does not know yet is looked
    up in a worker thread while other requests carry on."""
    def __init__(self):
        self.apps, self.at = {}, 0.0
        self.lock = threading.Lock()

    def refresh(self, force=False, unless_since=None):
        """Look the apps up again. unless_since: skip it if a look-up that started after that time has
        already finished (it may have been running while this caller waited for the lock)."""
        with self.lock:
            if unless_since is not None and self.at >= unless_since:
                return self.apps
            if force or time.time() - self.at > REFRESH_SECONDS:
                started = time.time()
                found = discover()
                if found or started - self.at > 300:
                    self.apps = found
                self.at = started
            return self.apps

    def keep_fresh(self):
        while True:
            try:
                self.refresh(force=True)
            except Exception as e:                        # docker hiccup: keep the old list, try again
                print("app list refresh failed: %s" % e, flush=True)
            time.sleep(REFRESH_SECONDS)

    async def get(self, app_id):
        asked = time.time()
        a = self.apps.get(app_id)
        if a is None and asked - self.at > 5:            # a freshly installed app: look again, off the loop
            a = (await asyncio.to_thread(self.refresh, True, asked)).get(app_id)
        return a


APPS = Apps()


def needs_login(app, path):
    if app["umbrel_login"]:
        return not any(fnmatch.fnmatch(path, p) for p in app["whitelist"])
    return any(fnmatch.fnmatch(path, p) for p in app["blacklist"])


# ------------------------------------------------------------------ HTTP plumbing
def _page(status, title, text):
    body = ("<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'>"
            "<title>%s</title><body style='font:16px system-ui;background:#111;color:#eee;display:grid;"
            "place-items:center;min-height:90vh;margin:0'><div style='max-width:32em;padding:24px'>"
            "<h2 style='margin:0 0 8px'>%s</h2><p style='color:#aaa'>%s</p></div>" % (title, title, text)).encode()
    return ("HTTP/1.1 %s\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %d\r\n"
            "Cache-Control: no-store\r\nConnection: close\r\n\r\n" % (status, len(body))).encode() + body


def _redirect(location, extra_headers=""):
    return ("HTTP/1.1 302 Found\r\nLocation: %s\r\nContent-Length: 0\r\nCache-Control: no-store\r\n%s"
            "Connection: close\r\n\r\n" % (location, extra_headers)).encode()


def _esc(s):
    return (s or "").replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


async def _pipe(reader, writer, half_close):
    try:
        while True:
            data = await reader.read(65536)
            if not data:
                break
            writer.write(data)
            await writer.drain()
    except (ConnectionError, asyncio.CancelledError, OSError):
        pass
    finally:
        if half_close:
            try:
                writer.write_eof()
            except (OSError, RuntimeError, AttributeError):
                pass


def _csp_set(value, directive, sources):
    """Content-Security-Policy value with one directive replaced (or added)."""
    parts = [p.strip() for p in value.split(";") if p.strip()]
    parts = [p for p in parts if p.split()[0].lower() != directive]
    parts.append(directive + " " + sources)
    return "; ".join(parts)


def _csp_add(value, directive, sources):
    """Content-Security-Policy value with sources added to one directive (created from default-src if missing)."""
    parts = [p.strip() for p in value.split(";") if p.strip()]
    names = [p.split()[0].lower() for p in parts]
    if directive in names:
        i = names.index(directive)
        if "'none'" in parts[i].split():
            parts[i] = directive + " " + sources
        else:
            parts[i] = parts[i] + " " + sources
    else:
        parts.append(directive + " " + sources)
    return "; ".join(parts)


def rewrite_response_head(head, mode, dash_host):
    """Adjust the upstream's response headers so app addresses can be shown inside the dashboard.
    mode "dashboard": the dashboard may frame the app addresses (frame-src gains https://*.<dashboard>).
    mode "app": the app may be framed by the dashboard only (X-Frame-Options dropped, frame-ancestors set)."""
    try:
        text = head.decode("latin-1")
    except Exception:
        return head
    lines = text.split("\r\n")
    if not lines or " 101 " in lines[0] + " ":
        return head
    out = [lines[0]]
    for ln in lines[1:]:
        if not ln:
            continue
        k, _, v = ln.partition(":")
        kl, v = k.strip().lower(), v.strip()
        if mode == "app" and kl == "x-frame-options":
            continue
        if kl == "content-security-policy":
            if mode == "dashboard":
                v = _csp_add(v, "frame-src", "'self' https://*.%s" % dash_host)
            elif "frame-ancestors" in v.lower():
                v = _csp_set(v, "frame-ancestors", "'self' https://%s" % dash_host)
            ln = "%s: %s" % (k.strip(), v)
        out.append(ln)
    return ("\r\n".join(out) + "\r\n\r\n").encode("latin-1")


# 2.18.17: added to every app page the router passes on. Apps that download through a form sent to a new window
# (Immich's "download several photos") leave their loading bar running for good where new windows open in the same
# page (Harrbor): the page is told it is leaving, then the answer turns out to be a file and the page stays. Such
# forms go to a hidden frame instead, which downloads the same file without the page ever "leaving".
HELPER_JS = b"""(function () {
  if (window.__studioRouterHelper) return; window.__studioRouterHelper = 1;
  function frame() {
    var f = document.getElementById("__studio_dl");
    if (!f) { f = document.createElement("iframe"); f.id = f.name = "__studio_dl"; f.setAttribute("aria-hidden", "true");
      f.style.cssText = "display:none"; (document.body || document.documentElement).appendChild(f); }
    return f.name;
  }
  function fix(form) {
    try {
      var t = (form.getAttribute("target") || "").toLowerCase(), m = (form.getAttribute("method") || "get").toLowerCase();
      if (t === "_blank" && m === "post" && /download/i.test(form.getAttribute("action") || "")) form.target = frame();
    } catch (e) {}
  }
  var sub = HTMLFormElement.prototype.submit;
  HTMLFormElement.prototype.submit = function () { fix(this); return sub.apply(this, arguments); };
  if (HTMLFormElement.prototype.requestSubmit) {
    var rs = HTMLFormElement.prototype.requestSubmit;
    HTMLFormElement.prototype.requestSubmit = function () { fix(this); return rs.apply(this, arguments); };
  }
  document.addEventListener("submit", function (e) { if (e.target && e.target.tagName === "FORM") fix(e.target); }, true);
})();
"""


def _escape_back_js():
    """Kit 2.18.22: Harrbor's "Escape goes back" (see the marked block at the end of static/studio.js), for app pages."""
    try:
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "static", "studio.js"), "rb") as f:
            s = f.read()
        a, b = s.index(b"/* @harrbor-escape-back"), s.index(b"/* @end-harrbor-escape-back */")
        return b"\n" + s[a:b]
    except (OSError, ValueError):
        return b""


HELPER_JS += _escape_back_js()
HELPER_JS += rb"""
;(function () {
  try {
    var hname = location.hostname || "";
    var isImmich = /^immich\./i.test(hname);
    var isWealth = /^wealthfolio\./i.test(hname);
    if (!isImmich && !isWealth) return;
    function mount() {
      var h = document.head || document.documentElement;
      if (!h) return;
      var cssId = isImmich ? "hb-immich-css" : "hb-wealthfolio-css";
      var cssHref = isImmich ? "/__studio_router/immich-extras.css" : "/__studio_router/wealthfolio-extras.css";
      var jsId = isImmich ? "hb-immich-js" : "hb-wealthfolio-js";
      var jsSrc = isImmich ? "/__studio_router/immich-extras.js" : "/__studio_router/wealthfolio-extras.js";
      if (!document.getElementById(cssId)) {
        var l = document.createElement("link");
        l.id = cssId; l.rel = "stylesheet"; l.href = cssHref;
        h.appendChild(l);
      }
      if (!document.getElementById(jsId)) {
        var sc = document.createElement("script");
        sc.id = jsId; sc.defer = true; sc.src = jsSrc;
        h.appendChild(sc);
      }
    }
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", mount, { once: true });
    else mount();
  } catch (e) {}
})();
"""


def _read_router_static(name):
    for root in (HOME, os.path.dirname(os.path.abspath(__file__))):
        fp = os.path.join(root, "static", name)
        if os.path.isfile(fp):
            with open(fp, "rb") as f:
                return f.read()
    return None


def _immich_session_ok(immich_app, cookie_hdr, auth_hdr):
    if not immich_app or (not cookie_hdr and not auth_hdr):
        return False
    ip = immich_app.get("app_ip") or "127.0.0.1"
    port = immich_app.get("app_port") or immich_app.get("proxy_port")
    if not port:
        return False
    hdrs = {"Accept": "application/json"}
    if cookie_hdr:
        hdrs["Cookie"] = cookie_hdr
    if auth_hdr:
        hdrs["Authorization"] = auth_hdr
    req = urllib.request.Request("http://%s:%d/api/users/me" % (ip, int(port)), headers=hdrs)
    try:
        with urllib.request.urlopen(req, timeout=3) as r:
            return r.status == 200
    except Exception:
        return False
HELPER_TAG = b'<script src="' + HELPER_PATH.encode() + b'"></script>'
HELPER_MAX = 3 * 1024 * 1024       # pages larger than this pass unchanged


def add_helper(body):
    """The page with the helper's script tag right after <head> (or at the start); unchanged if already there."""
    if HELPER_TAG in body:
        return body
    m = re.search(rb"<head[^>]*>", body[:65536], re.I)
    i = m.end() if m else 0
    return body[:i] + HELPER_TAG + body[i:]


def _with_length(head, n):
    """The response head with Content-Length n (and no ETag/Transfer-Encoding, as the body was changed)."""
    lines = head.decode("latin-1").split("\r\n")
    out = [lines[0]] + [ln for ln in lines[1:] if ln and ln.split(":", 1)[0].strip().lower()
                        not in ("content-length", "transfer-encoding", "etag", "content-md5")]
    out.append("Content-Length: %d" % n)
    return ("\r\n".join(out) + "\r\n\r\n").encode("latin-1")


class _Close(Exception):
    """The connection to the visitor cannot carry another request; close it."""


def _hdrs(lines):
    out = []
    for ln in lines[1:]:
        if ":" in ln:
            k, v = ln.split(":", 1)
            out.append((k.strip(), v.strip()))
    return out


async def _copy_exact(reader, writer, n):
    while n > 0:
        data = await reader.read(min(n, 65536))
        if not data:
            raise _Close()
        writer.write(data)
        await writer.drain()
        n -= len(data)


async def _copy_chunked(reader, writer):
    """Copy one chunked body (chunks, last chunk, trailers) and stop exactly at its end."""
    while True:
        line = await reader.readuntil(b"\r\n")
        writer.write(line)
        try:
            size = int(line.split(b";", 1)[0].strip() or b"0", 16)
        except ValueError:
            raise _Close()
        if size == 0:
            while True:
                t = await reader.readuntil(b"\r\n")
                writer.write(t)
                if t == b"\r\n":
                    await writer.drain()
                    return
        await _copy_exact(reader, writer, size + 2)          # the data and its CRLF


def _framing(headers):
    """("chunked"|"length"|None, length) of a message body, from its headers."""
    te = ",".join(v for k, v in headers if k.lower() == "transfer-encoding").lower()
    if "chunked" in te:
        return "chunked", 0
    cl = [v for k, v in headers if k.lower() == "content-length"]
    if cl:
        try:
            n = int(cl[0])
            if n >= 0:
                return "length", n
        except ValueError:
            pass
        raise _Close()
    return None, 0


async def _copy_body(reader, writer, headers):
    kind, n = _framing(headers)
    if kind == "chunked":
        await _copy_chunked(reader, writer)
    elif kind == "length" and n:
        await _copy_exact(reader, writer, n)


def _status(head):
    try:
        return int(head.split(b" ", 2)[1])
    except (IndexError, ValueError):
        return 0


def _set_connection(head, keep):
    """The response head without hop-by-hop connection headers, plus "Connection: close" if we will close."""
    lines = head.decode("latin-1").split("\r\n")
    out = [lines[0]] + [ln for ln in lines[1:] if ln and ln.split(":", 1)[0].strip().lower() not in ("connection", "keep-alive")]
    if not keep:
        out.append("Connection: close")
    return ("\r\n".join(out) + "\r\n\r\n").encode("latin-1")


async def _one(reader, writer, head, first):
    """Handle one request (head already read). Returns True if the connection may carry another request."""
    lines = head.decode("latin-1").split("\r\n")
    try:
        method, target, version = lines[0].split(" ", 2)
    except ValueError:
        return False
    headers = _hdrs(lines)
    hget = lambda name: next((v for k, v in headers if k.lower() == name), "")
    host = hget("host").split(":")[0].lower().rstrip(".")
    path_only = urllib.parse.urlsplit(target).path or "/"
    client_keep = version.strip().upper() == "HTTP/1.1" and "close" not in hget("connection").lower()

    if path_only == HEALTH_PATH:
        writer.write(_page("200 OK", "ok", "Umbrel Studio app router " + VERSION))
        return False
    if path_only == APPS_PATH:
        peer = (writer.get_extra_info("peername") or ("",))[0]
        if peer in ("127.0.0.1", "::1", "::ffff:127.0.0.1"):    # Studio's server only, not the tunnel
            body = json.dumps(APPS.apps).encode()
            writer.write(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nCache-Control: no-store\r\n"
                         b"Content-Length: %d\r\nConnection: close\r\n\r\n" % len(body) + body)
            return False
    if path_only == HELPER_PATH and len(host.split(".")) >= 3:
        writer.write(b"HTTP/1.1 200 OK\r\nContent-Type: text/javascript; charset=utf-8\r\nCache-Control: no-cache\r\n"
                     b"X-Content-Type-Options: nosniff\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % len(HELPER_JS) + HELPER_JS)
        return False
    _router_extras = {
        IMMICH_EXTRAS_JS_PATH: "immich-extras.js",
        IMMICH_EXTRAS_CSS_PATH: "immich-extras.css",
        WEALTHFOLIO_EXTRAS_JS_PATH: "wealthfolio-extras.js",
        WEALTHFOLIO_EXTRAS_CSS_PATH: "wealthfolio-extras.css",
    }
    if path_only in _router_extras and len(host.split(".")) >= 3:
        fname = _router_extras[path_only]
        ctype = "text/javascript; charset=utf-8" if fname.endswith(".js") else "text/css; charset=utf-8"
        data = _read_router_static(fname)
        if data is None:
            writer.write(_page("404 Not Found", "Not found", "App extras asset missing."))
            return False
        writer.write(("HTTP/1.1 200 OK\r\nContent-Type: %s\r\nCache-Control: no-cache\r\n"
                      "X-Content-Type-Options: nosniff\r\nContent-Length: %d\r\nConnection: close\r\n\r\n"
                      % (ctype, len(data))).encode("latin-1") + data)
        return False
    labels = host.split(".")
    mode = "app"
    if len(labels) == 2:
        # the dashboard itself (harrbor.com): pass it to Umbrel (or /studio/ to Studio) unchanged,
        # adding only that it may show this dashboard's own app addresses inside it
        mode, app, base, app_id = "dashboard", None, host, ""
    elif len(labels) < 3 or not LABEL.match(labels[0]):
        writer.write(_page("404 Not Found", "Not found", "This address does not name an app."))
        return False
    else:
        app_id, base = labels[0], ".".join(labels[1:])
        app = await APPS.get(app_id)
    if mode == "app" and not app:
        writer.write(_page("404 Not Found", "No app called “%s”" % _esc(app_id),
                           "No running Umbrel app has that name. App addresses use the app's id, e.g. "
                           "<b>immich.%s</b>. Open the app from your dashboard to be taken to the right address."
                           % _esc(base)))
        return False

    cookies = {}
    for part in ([] if mode == "dashboard" else hget("cookie").split(";")):
        if "=" in part:
            k, v = part.split("=", 1)
            cookies[k.strip()] = v.strip()

    # the hand-off from the dashboard: ticket -> cookie for this app's address
    if mode == "app" and path_only == AUTH_PATH:
        q = urllib.parse.parse_qs(urllib.parse.urlsplit(target).query)
        back = (q.get("r") or ["/"])[0]
        if not back.startswith("/") or back.startswith("//"):
            back = "/"
        if verify((q.get("t") or [""])[0], "t", host):
            c = sign({"k": "c", "h": host, "exp": time.time() + COOKIE_DAYS * 86400})
            writer.write(_redirect(back, "Set-Cookie: %s=%s; Path=/; Max-Age=%d; HttpOnly; Secure; SameSite=Lax\r\n"
                                   % (COOKIE, c, COOKIE_DAYS * 86400)))
        else:
            writer.write(_page("403 Forbidden", "Link expired", "Open the app again from your dashboard."))
        return False

    upscale_proxy = (mode == "app" and app_id == "immich" and path_only.startswith(UPSCALE_PROXY_PREFIX))
    portfolio_proxy = (mode == "app" and app_id == "wealthfolio" and path_only.startswith(PORTFOLIO_PROXY_PREFIX))
    if upscale_proxy:
        authed = bool(verify(cookies.get(COOKIE, ""), "c", host))
        if not authed:
            authed = await asyncio.to_thread(_immich_session_ok, app, hget("cookie"), hget("authorization"))
        if not authed:
            body = json.dumps({"error": "unauthorized"}).encode()
            writer.write(b"HTTP/1.1 401 Unauthorized\r\nContent-Type: application/json\r\nCache-Control: no-store\r\n"
                         b"Content-Length: %d\r\nConnection: close\r\n\r\n" % len(body) + body)
            return False
        fs_app = await APPS.get("howlesh-foto-scale")
        if not fs_app or not ((fs_app.get("app_ip") and fs_app.get("app_port")) or fs_app.get("proxy_port")):
            body = json.dumps({"error": "Foto Scale is not running"}).encode()
            writer.write(b"HTTP/1.1 502 Bad Gateway\r\nContent-Type: application/json\r\n"
                         b"Content-Length: %d\r\nConnection: close\r\n\r\n" % len(body) + body)
            return False
        new_target = "/api/upscale/" + target[len(UPSCALE_PROXY_PREFIX):]
        lines[0] = "%s %s %s" % (method, new_target, version)
        if fs_app.get("app_ip") and fs_app.get("app_port"):
            up_host, up_port = fs_app["app_ip"], fs_app["app_port"]
        else:
            up_host, up_port = "127.0.0.1", fs_app["proxy_port"]
    elif portfolio_proxy:
        if not verify(cookies.get(COOKIE, ""), "c", host):
            body = json.dumps({"error": "unauthorized"}).encode()
            writer.write(b"HTTP/1.1 401 Unauthorized\r\nContent-Type: application/json\r\nCache-Control: no-store\r\n"
                         b"Content-Length: %d\r\nConnection: close\r\n\r\n" % len(body) + body)
            return False
        new_target = "/api/" + target[len(PORTFOLIO_PROXY_PREFIX):]
        lines[0] = "%s %s %s" % (method, new_target, version)
        up_host, up_port = "127.0.0.1", int(os.environ.get("PORTFOLIO_PORT", "8095"))
    elif mode == "app" and needs_login(app, path_only) and not verify(cookies.get(COOKIE, ""), "c", host):
        if method in ("GET", "HEAD") and hget("upgrade") == "":
            writer.write(_redirect("https://%s/studio/app-login?h=%s&r=%s"
                                   % (base, urllib.parse.quote(host), urllib.parse.quote(target, safe=""))))
        else:
            writer.write(_page("401 Unauthorized", "Log in first", "Open this app from your Umbrel dashboard."))
        return False
    elif mode == "dashboard":
        up_host, up_port = "127.0.0.1", (STUDIO_PORT if path_only.startswith("/studio/") else DASHBOARD_PORT)
    elif app["app_ip"] and app["app_port"]:
        up_host, up_port = app["app_ip"], app["app_port"]
    elif app["proxy_port"]:
        up_host, up_port = "127.0.0.1", app["proxy_port"]
    else:
        writer.write(_page("502 Bad Gateway", "App not reachable", "The app is installed but not answering yet."))
        return False

    upgrade = hget("upgrade") != ""
    # kit 2.29, update guard: an app update sent straight to Umbrel's API skips the restore point and the tested-version
    # check, so it is refused here; Studio's dialog (Umbrel's own Update buttons) and the kit's Updates do it safely
    if mode == "dashboard" and method == "POST" and path_only.startswith("/trpc/") and "apps.update" in path_only[6:].split(","):
        body = json.dumps({"error": {"message": "App updates go through Harrbor's update guard (restore point first): use the app's "
                                     "Update button in the dashboard, or Settings > Software update > App updates.",
                                     "code": -32603, "data": {"code": "FORBIDDEN", "httpStatus": 403, "path": "apps.update"}}}).encode()
        writer.write(b"HTTP/1.1 403 Forbidden\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % len(body) + body)
        return False
    if mode == "dashboard" and supercharge and path_only in ("/mcp/server/download", "/mcp/server/upload") and not upgrade:
        fwd = [] if hget("x-forwarded-proto") else [("X-Forwarded-Proto", "https")]
        fwd += [] if hget("x-forwarded-host") else [("X-Forwarded-Host", host)]
        try:      # kit 2.28: Supercharge's file transfer over HTTP
            return await supercharge.handle_transfer(reader, writer, method, target, headers, client_keep, DASHBOARD_PORT, fwd)
        except (OSError, asyncio.TimeoutError, ConnectionError):
            return False
    if mode == "dashboard" and supercharge and path_only == "/mcp" and method == "POST" and not upgrade:
        fwd = [] if hget("x-forwarded-proto") else [("X-Forwarded-Proto", "https")]
        fwd += [] if hget("x-forwarded-host") else [("X-Forwarded-Host", host)]
        try:
            return await supercharge.handle_mcp(reader, writer, lines[0], headers, client_keep, DASHBOARD_PORT, fwd)
        except (OSError, asyncio.TimeoutError):
            writer.write(_page("502 Bad Gateway", "Not reachable", "Umbrel is not answering yet."))
            return False
    # Umbrel's Terminal while Supercharge (Terminal) is on: Umbrel checks the ticket, then the shell is ours
    shell = False
    if mode == "dashboard" and supercharge and upgrade and path_only == "/terminal":
        try:
            shell = supercharge.wants_shell(target)
        except Exception as e:
            print("supercharge:", repr(e), file=sys.stderr, flush=True)
    # a page (not a script, picture or API call): ask for it uncompressed so the helper can be added
    page = (mode == "app" and method == "GET" and not upgrade and "text/html" in hget("accept").lower()
            and hget("sec-fetch-dest").lower() in ("", "document", "iframe"))
    out = [lines[0]]
    for k, v in headers:
        kl = k.lower()
        if page and kl == "accept-encoding":
            continue
        if kl in ("connection", "keep-alive", "proxy-connection") and not upgrade:
            continue
        if shell and kl == "sec-websocket-extensions":
            continue                                  # our shell speaks plain frames
        if kl == "cookie" and mode == "app":
            v = "; ".join(p.strip() for p in v.split(";") if p.strip() and not p.strip().startswith(COOKIE + "="))
            if not v:
                continue
        out.append("%s: %s" % (k, v))
    if not upgrade:
        out.append("Connection: close")
    if not hget("x-forwarded-proto"):
        out.append("X-Forwarded-Proto: https")
    if not hget("x-forwarded-host"):
        out.append("X-Forwarded-Host: " + host)
    try:
        up_reader, up_writer = await asyncio.wait_for(asyncio.open_connection(up_host, up_port), 10)
    except (OSError, asyncio.TimeoutError):
        if mode == "app":
            threading.Thread(target=APPS.refresh, args=(True,), daemon=True).start()
        writer.write(_page("502 Bad Gateway", "Not reachable", "This part of your server is not answering yet."))
        return False
    try:
        up_writer.write(("\r\n".join(out) + "\r\n\r\n").encode("latin-1"))
        await up_writer.drain()

        if upgrade:
            # websockets: once switched, the connection belongs to the app until either side closes it
            to_app = asyncio.ensure_future(_pipe(reader, up_writer, True))
            try:
                rhead = await asyncio.wait_for(up_reader.readuntil(b"\r\n\r\n"), 120)
            except (asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError, ConnectionError):
                to_app.cancel()
                return False
            if shell and _status(rhead) == 101:
                to_app.cancel()
                up_writer.close()                     # Umbrel accepted the ticket; its own shell is not used
                writer.write(rhead)
                await writer.drain()
                await supercharge.host_shell(reader, writer, target)
                return False
            writer.write(rewrite_response_head(rhead, mode, base) if not (mode == "dashboard" and path_only.startswith("/studio/")) else rhead)
            await _pipe(up_reader, writer, False)
            to_app.cancel()
            return False

        # the request body (if any) goes up while the answer comes back; both are framed, so the
        # connection to the visitor ends exactly where the next request begins
        to_app = asyncio.ensure_future(_copy_body(reader, up_writer, headers))
        while True:
            try:
                rhead = await asyncio.wait_for(up_reader.readuntil(b"\r\n\r\n"), 120)
            except (asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError, ConnectionError):
                to_app.cancel()
                return False
            code = _status(rhead)
            if 100 <= code < 200 and code != 101:
                writer.write(rhead)                   # "100 Continue" and friends: pass on, then the real answer
                await writer.drain()
                continue
            break
        rlines = rhead.decode("latin-1").split("\r\n")
        rheaders = _hdrs(rlines)
        if method == "HEAD" or code in (204, 304):
            kind = "none"
        else:
            try:
                kind = _framing(rheaders)[0] or "close"
            except _Close:
                kind = "close"
        keep = client_keep and kind != "close"
        if not (mode == "dashboard" and path_only.startswith("/studio/")):
            rhead = rewrite_response_head(rhead, mode, base)   # Studio's own pages carry their own rules
        if page and code == 200 and kind == "length":
            ctype = next((v for k, v in rheaders if k.lower() == "content-type"), "").lower()
            enc = next((v for k, v in rheaders if k.lower() == "content-encoding"), "").lower()
            n = _framing(rheaders)[1]
            if ctype.startswith("text/html") and enc in ("", "identity") and 0 < n <= HELPER_MAX:
                body = await asyncio.wait_for(up_reader.readexactly(n), 60)
                body = add_helper(body)
                writer.write(_set_connection(_with_length(rhead, len(body)), keep) + body)
                kind = "none"
                rhead = None
        if rhead is not None:
            writer.write(_set_connection(rhead, keep))
        if kind == "close":
            await _pipe(up_reader, writer, False)    # no length given: the answer ends when the app closes
        elif kind != "none":
            await _copy_body(up_reader, writer, rheaders)
        await writer.drain()
        if keep:
            try:
                await asyncio.wait_for(asyncio.shield(to_app), 0.5)   # normally done long before the answer ends
            except Exception:
                keep = False
        if not to_app.done():
            to_app.cancel()                           # answered before the whole body arrived: start afresh
            keep = False
        elif to_app.exception() is not None:
            keep = False
        return keep
    finally:
        try:
            up_writer.close()
        except Exception:
            pass


async def handle(reader, writer):
    first = True
    try:
        while True:
            try:
                head = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 60 if first else IDLE_SECONDS)
            except (asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError, ConnectionError):
                return
            try:
                again = await _one(reader, writer, head, first)
            except (_Close, asyncio.IncompleteReadError, asyncio.LimitOverrunError, ConnectionError):
                return
            first = False
            if not again:
                return
    except Exception as e:  # never let one request take the service down
        print("router error:", repr(e), file=sys.stderr, flush=True)
    finally:
        try:
            await asyncio.wait_for(writer.drain(), 10)   # finish sending our own short answers
        except Exception:
            pass
        try:
            writer.close()
        except Exception:
            pass


async def main():
    _secret()
    server = await asyncio.start_server(handle, "0.0.0.0", PORT, limit=65536)   # answer first, then look apps up
    threading.Thread(target=APPS.keep_fresh, daemon=True).start()
    print("Umbrel Studio app router %s on port %d" % (VERSION, PORT), flush=True)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "apps":       # diagnostics: what the router sees
        print(json.dumps(discover(), indent=2))
    else:
        asyncio.run(main())
