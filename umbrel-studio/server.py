#!/usr/bin/env python3
"""Umbrel Studio service.

Serves the Studio files and stores your Studio settings and uploaded images on the server.
Reached through the Cloudflare tunnel at https://<dashboard>/studio/... (same address as the
dashboard, so the dashboard's security rules allow it). Every change is checked against your
Umbrel login: the request must carry a valid Umbrel session token.

Paths (all under /studio):
  GET    /studio/studio.js, /studio/studio.css     the Studio code
  GET    /studio/api/health                        "ok"
  GET    /studio/api/config                        current settings (JSON)
  PUT    /studio/api/config                        save settings            (login required)
  POST   /studio/api/images?kind=wallpaper         upload an image           (login required)
  DELETE /studio/api/images/<name>                 delete an uploaded image  (login required)
  PUT    /studio/api/files/<studio.js|studio.css>  update the Studio code    (login required)
  GET    /studio/media/<name>                      an uploaded image
  GET    /studio/api/apps                          app id -> its own address (login required)
  GET    /studio/api/app-ticket?h=<app address>    short-lived pass for the app router (login required)
  GET    /studio/app-login?h=..&r=..               page the app router sends browsers to, to check the login
  GET    /studio/open?port=..&path=..              sends a new tab on to the app on that port (no login needed)
  GET    /studio/api/setup-exe                      Harrbor-Setup-<kit>.exe: sets up a new server from a Windows PC
  GET    /studio/api/backups                        Backup tab: saved backups (POST {note}: make one; /act {name,action})
  POST   /studio/api/ai/android-key {pin}           kit 2.30: the Android signing key as a zip (login + PIN)
  GET    /studio/api/ai/guide-doc                   kit 2.33: the guide for any AI, Markdown (login; no secrets)
  GET    /studio/api/harrbor/speedtest              kit 2.33: speed test results (POST: add one from an app or browser)
  GET    /studio/api/harrbor/speedtest/ask          kit 2.33: the current "Run in my apps" request (POST {presets, full}: make one, 15 min)
  POST   /studio/api/harrbor/speedtest/save {name, ids}   kit 2.33: keep those runs as a named benchmark (GET speedtest lists "saved")
  POST   /studio/api/harrbor/speedtest/delete {id}        kit 2.33: delete a saved benchmark
  GET    /studio/api/updates                        Updates tab: last check, running job, saved versions, history
  GET    /studio/api/updates/job?id=..              one job: log, what changed, report to share
  POST   /studio/api/updates/run      {action,arg}  check | ubuntu | reboot | umbrel | app | snapshot | restore
  GET    /studio/api/updates/lock                   running versions against the tested ones (versions.lock)
  GET    /studio/api/updates/guard?app=..           what the update guard shows before an app update
  POST   /studio/api/updates/kit      (zip)         install an uploaded Server Kit zip (Studio and the kit)
  POST   /studio/api/updates/keep     {id,on}       keep a saved version for good / let it be cleaned up
  POST   /studio/api/updates/delete   {id}          delete a saved version
  Supercharge (ai_console.py; all signed in): root access through Umbrel's MCP and Terminal while you allow it
  GET    /studio/api/ai/status                      on? until when? PIN set? which parts (opts)
  GET    /studio/api/ai/help                        plain-text guide for an AI
  POST   /studio/api/ai/on        {pin, minutes}    switch on                  (PIN)
  POST   /studio/api/ai/off                         switch off                 (no PIN)
  POST   /studio/api/ai/options   {mcp, terminal}   which parts it opens up (AI agents' root tools, Terminal shell)
  POST   /studio/api/ai/pin       {old, new}        create or change the PIN   (current PIN once one is set)
  POST   /studio/api/ai/run       {cmd, timeout, cwd, background}   run a command as root      (while on)
  GET    /studio/api/ai/job?id=..&from=..           a background job's state and output       (while on)
  POST   /studio/api/ai/job/stop  {id}              stop a background job                     (while on)
  GET    /studio/api/ai/file?path=..                read a file                               (while on)
  PUT    /studio/api/ai/file?path=..&mode=..        write a file (body = contents)            (while on)
  GET    /studio/api/ai/log?n=..                    activity log
  Network diagnostics (Studio > Optimizations)
  GET    /studio/api/diag/server                    the server's own view: load, memory, disk, apps, inside hops (login)
  GET    /studio/api/diag/blob?kb=N                 N KB of random bytes, never cached (download speed)         (login)
  POST   /studio/api/diag/echo                      counts the bytes sent (upload speed, up to 4 MB)            (login)
  Off-site backup (kit 2.24; lib/offsite.py, restic to Hetzner Object Storage)
  GET    /studio/api/offsite                        connected?, last backup, versions, size, running, restore (login)
  POST   /studio/api/offsite/setup {endpoint,bucket,key,secret,password}  connect (secrets go to the tool on stdin) (login)
  POST   /studio/api/offsite/run | versions | forget  back up now / refresh the versions / disconnect (login)
  POST   /studio/api/offsite/restore {version,folders}  copy folders from a version into Files > Restored (login)
  GET    /studio/api/notices                        notices worth a look (updates, backups, server health, AI Access on) (login)
  POST   /studio/api/notices/act  {action,id,..}    later | hide | mark (what: backup) | ignore-containers | ai-off (login)
  GET    /studio/api/notices/phones                 how many Harrbor phones get notices (login)
  POST   /studio/api/notices/phones {label}         a key for one phone's notices (login; Harrbor asks for it)
  DELETE /studio/api/notices/phones                 stop notices on every phone (login)
  GET    /studio/api/notices/phone?key=K            the notices, for Harrbor on a phone while it is closed (that key only)
"""
import base64
import hashlib
import io
import json
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

BASE = os.environ.get("STUDIO_HOME", os.path.dirname(os.path.abspath(__file__)))
STATIC = os.path.join(BASE, "static")
DATA = os.path.join(BASE, "data")
MEDIA = os.path.join(DATA, "media")
APP_ICONS = os.path.join(DATA, "app-icons")
CONFIG = os.path.join(DATA, "config.json")
PORT = int(os.environ.get("STUDIO_PORT", "8790"))
UMBREL = os.environ.get("STUDIO_UMBREL", "http://127.0.0.1:80")
VERSION = "2.37.0"

STATIC_FILES = {"studio.js": "application/javascript; charset=utf-8", "studio.css": "text/css; charset=utf-8",
                "sw.js": "application/javascript; charset=utf-8"}
# kit 2.33: a 2-second black video, 16x16, muted, for the speed test: browsers keep the screen on while a video
# plays, so a phone does not lock during a long test even where the wake lock is not offered (no login needed)
AWAKE = {"keepawake.webm": (base64.b64decode("GkXfo59ChoEBQveBAULygQRC84EIQoKEd2VibUKHgQJChYECGFOAZwEAAAAAAAH9EU2bdLpNu4tTq4QVSalmU6yBoU27i1OrhBZUrmtTrIHYTbuMU6uEElTDZ1OsggEeTbuMU6uEHFO7a1OsggHn7AEAAAAAAABZAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVSalmsirXsYMPQkBNgI1MYXZmNjAuMTYuMTAwV0GNTGF2ZjYwLjE2LjEwMESJiECfQAAAAAAAFlSua8GuAQAAAAAAADjXgQFzxYjRhGmStSDuFZyBACK1nIN1bmSIgQCGhVZfVlA4g4EBI+ODhDuaygDgibCBELqBEJqBAhJUw2f8c3OgY8CAZ8iaRaOHRU5DT0RFUkSHjUxhdmY2MC4xNi4xMDBzc9ZjwItjxYjRhGmStSDuFWfIoUWjh0VOQ09ERVJEh5RMYXZjNjAuMzEuMTAyIGxpYnZweGfIoUWjiERVUkFUSU9ORIeTMDA6MDA6MDIuMDAwMDAwMDAwAB9DtnXD54EAo6OBAACAEAIAnQEqEAAQAABHCIWFiJmEiAICAAwNYAD+/6tQgKOZgQPoALEBAAEQEAAYADA/9AwAAAD+/6tQgBxTu2uRu4+zgQC3iveBAfGCAZ/wgQM="), "video/webm"),
         "keepawake.mp4": (base64.b64decode("AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAMvbW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAAD6AAAB9AAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAll0cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAABAAAAAAAAB9AAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAABAAAAAQAAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAAAfQAAAAAAABAAAAAAHRbWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAABAAAAAgABVxAAAAAAALWhkbHIAAAAAAAAAAHZpZGUAAAAAAAAAAAAAAABWaWRlb0hhbmRsZXIAAAABfG1pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACRkaW5mAAAAHGRyZWYAAAAAAAAAAQAAAAx1cmwgAAAAAQAAATxzdGJsAAAAvHN0c2QAAAAAAAAAAQAAAKxhdmMxAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAABAAEABIAAAASAAAAAAAAAABFUxhdmM2MC4zMS4xMDIgbGlieDI2NAAAAAAAAAAAAAAAGP//AAAAMmF2Y0MBZAAK/+EAF2dkAAqs2V7ARAAAAwAEAAADAAg8SJZYAQAEaO+Py/34+AAAAAAQcGFzcAAAAAEAAAABAAAAFGJ0cnQAAAAAAAALQAAAC0AAAAAYc3R0cwAAAAAAAAABAAAAAgAAQAAAAAAUc3RzcwAAAAAAAAABAAAAAQAAABxzdHNjAAAAAAAAAAEAAAABAAAAAgAAAAEAAAAcc3RzegAAAAAAAAAAAAAAAgAAAsQAAAAMAAAAFHN0Y28AAAAAAAAAAQAAA18AAABidWR0YQAAAFptZXRhAAAAAAAAACFoZGxyAAAAAAAAAABtZGlyYXBwbAAAAAAAAAAAAAAAAC1pbHN0AAAAJal0b28AAAAdZGF0YQAAAAEAAAAATGF2ZjYwLjE2LjEwMAAAAAhmcmVlAAAC2G1kYXQAAAKqBgX//6bcRem95tlIt5Ys2CDZI+7veDI2NCAtIGNvcmUgMTY0IHIzMTA4IDMxZTE5ZjkgLSBILjI2NC9NUEVHLTQgQVZDIGNvZGVjIC0gQ29weWxlZnQgMjAwMy0yMDIzIC0gaHR0cDovL3d3dy52aWRlb2xhbi5vcmcveDI2NC5odG1sIC0gb3B0aW9uczogY2FiYWM9MSByZWY9MSBkZWJsb2NrPTE6MDowIGFuYWx5c2U9MHgzOjB4MyBtZT1oZXggc3VibWU9MiBwc3k9MSBwc3lfcmQ9MS4wMDowLjAwIG1peGVkX3JlZj0wIG1lX3JhbmdlPTE2IGNocm9tYV9tZT0xIHRyZWxsaXM9MCA4eDhkY3Q9MSBjcW09MCBkZWFkem9uZT0yMSwxMSBmYXN0X3Bza2lwPTEgY2hyb21hX3FwX29mZnNldD0wIHRocmVhZHM9MSBsb29rYWhlYWRfdGhyZWFkcz0xIHNsaWNlZF90aHJlYWRzPTAgbnI9MCBkZWNpbWF0ZT0xIGludGVybGFjZWQ9MCBibHVyYXlfY29tcGF0PTAgY29uc3RyYWluZWRfaW50cmE9MCBiZnJhbWVzPTMgYl9weXJhbWlkPTIgYl9hZGFwdD0xIGJfYmlhcz0wIGRpcmVjdD0xIHdlaWdodGI9MSBvcGVuX2dvcD0wIHdlaWdodHA9MSBrZXlpbnQ9MjUwIGtleWludF9taW49MSBzY2VuZWN1dD00MCBpbnRyYV9yZWZyZXNoPTAgcmNfbG9va2FoZWFkPTEwIHJjPWNyZiBtYnRyZWU9MSBjcmY9MjMuMCBxY29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0aW89MS40MCBhcT0xOjEuMDAAgAAAABJliIQAFv/sf8JVf9ECkR5tf/EAAAAIQZohGIK//vA="), "video/mp4")}
IMAGE_TYPES = {"image/jpeg": ".jpg", "image/png": ".png", "image/webp": ".webp", "image/gif": ".gif",
               "image/svg+xml": ".svg", "image/avif": ".avif"}
MEDIA_NAME = re.compile(r"^[a-f0-9]{20}\.(jpg|png|webp|gif|svg|avif)$")
MAX_IMAGE = 30 * 1024 * 1024
MAX_CONFIG = 512 * 1024
MAX_STATIC = 2 * 1024 * 1024
LOCK = threading.Lock()

try:  # the app router lives next to this file (app_router.py); without it the app features are off
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import app_router
except Exception:
    app_router = None
try:  # the AI Access Console lives next to this file too (ai_console.py)
    import ai_console
except Exception:
    ai_console = None
LABEL = re.compile(r"^[a-z0-9][a-z0-9-]{0,62}$")


KIT_DIRS = [os.environ.get("SERVER_KIT_DIR", ""), "/opt/server-kit", "/root/server-kit"]
UMBREL_DATA = os.environ.get("UMBREL_DATA", "/opt/umbrel/data")
KIT_SKIP = re.compile(r"(^|/)(cloudflare-ready|studio-data|__pycache__|\.git)(/|$)|\.pyc$|^versions\.lock$|^saved-settings\.conf$")
FIRST_APPS = ["cloudflared", "nextcloud", "onlyoffice-nextcloud"]   # the tunnel first: everything else is reached through it


def run(cmd, timeout=20):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout.strip()
    except Exception:
        return ""


def versions_lock():
    """versions.lock describing this server right now: the exact UmbrelOS image and the installed apps."""
    img_id = run(["docker", "inspect", "-f", "{{.Image}}", "umbrel"])
    digests = run(["docker", "image", "inspect", "-f", "{{range .RepoDigests}}{{println .}}{{end}}", img_id]) if img_id else ""
    image = next((d for d in digests.split() if d.startswith("dockurr/umbrel@sha256:")), "")
    ver = re.search(r'"version"\s*:\s*"([^"]+)"', run(["docker", "exec", "umbrel", "sh", "-c", "grep -m1 '\"version\"' /opt/umbreld/package.json"]) or "")
    apps, versions = [], []
    try:
        names = sorted(n for n in os.listdir(os.path.join(UMBREL_DATA, "app-data")) if re.match(r"^[a-z0-9-]+$", n))
    except OSError:
        names = []
    for n in sorted(names, key=lambda x: (FIRST_APPS.index(x) if x in FIRST_APPS else 99, x)):
        apps.append(n)
        try:
            m = re.search(r'^version:\s*"?([^"\n]+)"?', open(os.path.join(UMBREL_DATA, "app-data", n, "umbrel-app.yml")).read(), re.M)
            if m:
                versions.append("%s=%s" % (n, m.group(1).strip()))
        except OSError:
            pass
    host = run(["hostname"]) or "server"
    lines = [
        "# The versions running on %s when this kit was downloaded (Studio > Backup > Download installers)." % host,
        "# The base installer installs exactly this UmbrelOS. Edit UMBREL_APPS to install fewer or more apps.",
        'LOCK_MADE="%s from %s"' % (time.strftime("%Y-%m-%d %H:%M"), host),
        'UMBREL_VERSION="%s"' % (ver.group(1) if ver else ""),
        'UMBREL_IMAGE="%s"' % (image or "dockurr/umbrel:latest"),
        "# Umbrel apps to install, in this order (the tunnel first: everything else is reached through it)",
        'UMBREL_APPS="%s"' % " ".join(apps or FIRST_APPS),
        "# App versions at the time (Umbrel's App Store installs its current version; the installer reports differences)",
        'APP_VERSIONS="%s"' % " ".join(versions),
        "# Docker on that server (kit 2.29: the update guard compares it)",
        'DOCKER_VERSION="%s"' % run(["docker", "version", "--format", "{{.Server.Version}}"]),
        'STUDIO_VERSION_MADE="%s"' % VERSION,
    ]
    return "\n".join(lines) + "\n"



# ---------------------------------------------------------------- network diagnostics (Studio > Optimizations)
DIAG_MAX = 4 * 1024 * 1024


def _ms_get(url, timeout=5):
    """(milliseconds, HTTP status or error text) for one local request."""
    t = time.time()
    try:
        with urllib.request.urlopen(url, timeout=timeout) as r:
            r.read(2048)
            code = r.status
    except urllib.error.HTTPError as e:
        code = e.code
    except Exception as e:
        code = type(e).__name__
    return round((time.time() - t) * 1000, 1), code


def _run(cmd, timeout=5):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout
    except Exception:
        return ""


_PS = {"at": 0, "out": ""}
_HB = {"at": 0, "code": 0, "j": None}      # the Harrbor state, kept a few seconds


def docker_ps():
    """docker ps -a, kept 30 seconds (the notices, the health check and the diagnostics all ask)."""
    if time.time() - _PS["at"] > 30:
        _PS.update(out=_run(["docker", "ps", "-a", "--format", "{{.Names}}|{{.Status}}"]), at=time.time())
    return _PS["out"]


def diag_server(light=False):
    """What the server itself sees right now: load, memory, disk, its own apps, and the inside hops.
    light=True (the notices): skips the inside hops and fail2ban's count, which take a few hundred ms."""
    t0 = time.time()
    out = {"time": time.strftime("%Y-%m-%d %H:%M:%S %z"), "studio": VERSION}
    try:
        out["load"] = [float(x) for x in open("/proc/loadavg").read().split()[:3]]
        out["cpus"] = os.cpu_count()
        mem = {}
        for line in open("/proc/meminfo"):
            k, v = line.split(":", 1)
            mem[k] = int(v.split()[0]) // 1024
        out["memory_mb"] = {"total": mem.get("MemTotal"), "available": mem.get("MemAvailable"),
                            "swap_total": mem.get("SwapTotal"), "swap_free": mem.get("SwapFree")}
        out["uptime_h"] = round(float(open("/proc/uptime").read().split()[0]) / 3600, 1)
    except OSError:
        pass
    du = shutil.disk_usage("/")
    out["disk_gb"] = {"total": round(du.total / 1e9, 1), "free": round(du.free / 1e9, 1)}
    # the hops inside the server: Umbrel itself, the app router in front of it, Studio's own Umbrel login check
    if not light:
        router = "http://127.0.0.1:%s/__studio_router_health" % (kit_setting("ROUTER_PORT") or "8791")
        out["inside_ms"] = {"umbrel": _ms_get(UMBREL + "/"), "router": _ms_get(router),
                            "umbrel_api": _ms_get(UMBREL + "/trpc/system.status")}
    ps = docker_ps()
    cont = {}
    for line in ps.splitlines():
        n, _, st = line.partition("|")
        if not st:      # an older docker without --format: name is the last column, status the rest
            continue
        cont[n.strip()] = st.strip()
    out["containers"] = cont
    # stopped on purpose by the kit (IMMICH_ML="off") is not a fault (2.18.17)
    off = {"immich_machine-learning_1"} if (kit_setting("IMMICH_ML") or "").lower() == "off" else set()
    out["containers_off"] = sorted(n for n in cont if n in off and not cont[n].startswith("Up"))
    out["containers_not_up"] = sorted(n for n, st in cont.items() if (not st.startswith("Up") or "unhealthy" in st) and n not in off)
    if not light:
        f2b = _run(["fail2ban-client", "status", "sshd"], 3)
        m = re.search(r"Currently banned:\s*(\d+)", f2b)
        out["ssh_blocked_now"] = int(m.group(1)) if m else None
    out["took_ms"] = round((time.time() - t0) * 1000, 1)
    return out


_SF = {"key": None, "v": ""}


def studio_files():
    """Fingerprint of Studio's files, the same ?v= that install.sh puts in the dashboard page: an open dashboard
    whose own ?v= differs is running an older Studio and offers a reload."""
    try:
        st = [os.stat(os.path.join(STATIC, n)) for n in ("studio.js", "studio.css")]
        key = tuple((x.st_mtime_ns, x.st_size) for x in st)
        if key != _SF["key"]:
            h = hashlib.sha1()
            for n in ("studio.js", "studio.css"):
                with open(os.path.join(STATIC, n), "rb") as f:
                    h.update(f.read())
            _SF.update(key=key, v=h.hexdigest()[:10])
        return _SF["v"]
    except OSError:
        return ""


# ---------------------------------------------------------------- notices (small cards in the dashboard)
NOTICES = os.path.join(DATA, "notices.json")
NOTICE_ID = re.compile(r"^[a-z][a-z0-9_.:-]{0,80}$")
NOTICES_DEFAULT = {"snooze": {}, "ignore_containers": ["immich_machine-learning_1"]}   # stopped on purpose (2026-11-27)


def notices_state():
    try:
        st = json.load(open(NOTICES))
        if isinstance(st, dict):
            for k, v in NOTICES_DEFAULT.items():
                st.setdefault(k, json.loads(json.dumps(v)))
            return st
    except (OSError, ValueError):
        pass
    return json.loads(json.dumps(NOTICES_DEFAULT))


# Harrbor on Android checks the notices every 30 minutes while it is closed (kit 2.15). Umbrel's login needs a
# cookie and a token the app's background job does not have, so each phone gets its own key instead: it can only
# read the notices (titles and texts), only the key's fingerprint is kept, and Apps > Stop phone notices drops them.
PHONE_KEY = re.compile(r"^hk_[0-9a-f]{48}$")


def phone_key_new(label):
    with LOCK:
        st = notices_state()
        keys = st.setdefault("phones", {})
        key = "hk_" + os.urandom(24).hex()
        keys[hashlib.sha256(key.encode()).hexdigest()] = {"label": str(label)[:60], "made": time.time(), "used": 0}
        for h in sorted(keys, key=lambda k: keys[k].get("made", 0))[:-10]:     # ten phones at most
            del keys[h]
        notices_save(st)
    return key


def phone_key_ok(key):
    if not PHONE_KEY.match(key or ""):
        return False
    h = hashlib.sha256(key.encode()).hexdigest()
    with LOCK:
        st = notices_state()
        k = st.get("phones", {}).get(h)
        if not k:
            return False
        if time.time() - k.get("used", 0) > 3600:      # note when it was last used, at most hourly
            k["used"] = time.time()
            notices_save(st)
    return True


SPEED_FILE = os.path.join(DATA, "speedtests.json")      # kit 2.33: speed test results (the last 40)
SPEED_ASK = os.path.join(DATA, "speedtest-ask.json")    # kit 2.33: "Run in my apps": one request, open apps run it once
SPEED_ASK_TTL = 900
SPEED_SAVED = os.path.join(DATA, "speedtest-saved.json")  # kit 2.33: named benchmarks, kept for good (the last 50)


def speed_runs():
    runs = load_json(SPEED_FILE, [])
    runs = runs if isinstance(runs, list) else []
    for i, r in enumerate(runs):       # runs from before ids: one from the time and place
        if isinstance(r, dict) and not isinstance(r.get("id"), str):
            r["id"] = "a%s-%d" % (r.get("at", 0), i)
    return [r for r in runs if isinstance(r, dict)]
SPEED_KEYS = ("engine", "family", "platform", "app", "screen", "load_ready", "load_fcp", "load_lcp", "load_dom", "load_ttfb",
              "panel_fps", "panel_slow", "panel_worst", "glass_fps", "glass_slow", "glass_worst", "build_ms",
              # kit 2.33 (thorough): opening animation, tabs, app dial, apps in windows, the dashboard with apps open
              "open_fps", "open_slow", "open_worst", "intro", "tab_ms", "dial_fps", "dial_slow", "dial_worst",
              "apps_n", "apps_ids", "app_open_ms", "app_open_max", "app_open_fps", "app_open_slow", "app_open_worst",
              "app_switch_ms", "apps_home_ms", "multi_glass_fps", "multi_glass_slow", "multi_glass_worst",
              "multi_panel_fps", "multi_panel_slow", "multi_panel_worst",
              # Umbrel's own menus: Settings, its scrolling list and sub-menus, closing, the App Store, Live usage
              "um_settings_ms", "um_settings_fps", "um_settings_worst", "um_scroll_fps", "um_scroll_slow", "um_scroll_worst",
              "um_sub_ms", "um_sub_fps", "um_sub_worst", "um_close_ms", "um_close_fps", "um_close_worst",
              "um_store_ms", "um_store_fps", "um_store_worst", "um_usage_ms", "um_usage_fps", "um_usage_worst",
              "um_files_ms", "um_files_fps", "um_files_worst",
              # every menu: how many, median and slowest (and which), smoothness; the list itself is kept as "menus"
              "menus_n", "menu_ms", "menu_max", "menu_max_name", "menu_fps", "menu_worst",
              "preset", "mode", "sid")


def load_json(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def save_json(path, v):
    atomic_write(path, json.dumps(v, indent=1).encode())


def notices_save(st):
    now = time.time()
    st["snooze"] = {k: v for k, v in st.get("snooze", {}).items() if v > now}
    atomic_write(NOTICES, json.dumps(st, indent=1).encode())


def kit_version():
    kit = kit_dir()
    try:
        m = re.search(r'KIT_VERSION="([^"]+)"', open(os.path.join(kit, "setup.sh")).read()) if kit else None
        return m.group(1) if m else ""
    except OSError:
        return ""


def _ago(ts):
    d = (time.time() - ts) / 86400
    return "today" if d < 1 else "yesterday" if d < 2 else "%d days ago" % d


def notices_list():
    """Things worth a look, worked out on the server. Each has an id that changes when the situation does, so
    hiding one hides only that situation (e.g. "16 updates"), not the next one."""
    st, now, out = notices_state(), time.time(), []
    def add(nid, level, title, text, actions=None):
        nid = re.sub(r"[^a-z0-9_.:-]", "-", nid.lower())[:80]
        if st["snooze"].get(nid, 0) > now:
            return
        out.append({"id": nid, "level": level, "title": title, "text": text, "actions": actions or []})
    upd = [{"label": "Open Updates", "tab": "updates"}]
    # Immich keeps its photos in Files > Home > Immich (set up 29 Nov 2026): its storage folder in the app's data is
    # a link to there, so photos survive anything that happens to the app. If that link is gone (a reinstall, an
    # unusual Umbrel update), new photos would land inside the app again: say so, do not guess a fix.
    udata = os.environ.get("UMBREL_DATA", "/opt/umbrel/data")
    up = os.path.join(udata, "app-data", "immich", "data", "upload")
    if os.path.isdir(os.path.join(udata, "home", "Immich")) and os.path.isdir(os.path.dirname(up)) and not os.path.islink(up):
        add("immich-storage", "warn", "Immich is not saving to Files",
            "Immich no longer keeps its photos in Files > Home > Immich: the link from the app to that folder is missing, "
            "so new photos go into the app's own folder, which an uninstall deletes. Your photos in Files are untouched. "
            "Ask Claude (AI Access) to link it again.")
    # updates: the last "Check for updates" (Studio > Updates)
    state = os.environ.get("SERVER_KIT_STATE", "/var/lib/server-kit")
    try:
        chk = json.load(open(os.path.join(state, "last-check.json")))
    except (OSError, ValueError):
        chk = None
    if not chk:
        add("check-never", "info", "Check for updates", "Updates have not been checked on this server yet.", upd)
    else:
        try:
            when = time.mktime(time.strptime(chk.get("checked", ""), "%Y-%m-%dT%H:%M:%SZ")) - time.timezone
        except ValueError:
            when = 0
        if now - when > 7 * 86400:
            add("check-old:%d" % (when // 86400), "info", "Check for updates",
                "The last check was %s. A new check takes about a minute." % _ago(when), upd)
        parts = []
        n = len((chk.get("ubuntu") or {}).get("pending") or [])
        if n:
            parts.append("%d Ubuntu package%s" % (n, "" if n == 1 else "s"))
        if (chk.get("umbrel") or {}).get("update"):
            parts.append("a new UmbrelOS")
        def _done(a):   # already updated in Umbrel's App Store since the check (2.18.17)
            try:
                y = open(os.path.join(UMBREL_DATA, "app-data", a.get("id") or "", "umbrel-app.yml")).read()
                m = re.search(r'^version:\s*"?([^"\n]+)"?', y, re.M)
                return bool(m and a.get("version") and m.group(1) == a.get("version"))
            except (OSError, AttributeError, TypeError):
                return False
        apps = [(a.get("id") or a.get("name") or "?") if isinstance(a, dict) else str(a) for a in ((chk.get("apps") or {}).get("updates") or [])
                if not (isinstance(a, dict) and _done(a))]
        if apps:
            parts.append("app%s: %s" % ("" if len(apps) == 1 else "s", ", ".join(apps)))
        if parts:
            add("updates:%d:%d:%s" % (n, bool((chk.get("umbrel") or {}).get("update")), ",".join(apps))[:80], "info", "Updates are ready",
                "From the last check: " + "; ".join(parts) + ". Each update saves your setup first, so it can be undone.", upd)
    if os.path.exists("/var/run/reboot-required"):
        add("reboot", "warn", "Ubuntu asks for a restart", "Some installed updates only take effect after a restart (Updates > Restart the server; 2-3 minutes offline).", upd)
    # (no backup or installer reminders: the server makes a backup every day when the setup changed, and the
    # off-site backup saves the whole server every night)
    # Cloudflare's automatic cache check (setup.sh autocache; every 30 minutes when apps change, weekly anyway)
    try:
        ac = json.load(open(os.path.join(state, "autocache.json")))
    except (OSError, ValueError):
        ac = None
    if ac:
        new = ac.get("added_last") or []
        if new and now - ac.get("added_at", 0) < 3 * 86400:
            add("autocache-added:%d" % (ac.get("added_at", 0) // 60), "info", "Cloudflare keeps more files now",
                "Found static files Cloudflare was skipping, and set it to keep them: " + ", ".join(new[:6]) +
                (" and %d more" % (len(new) - 6) if len(new) > 6 else "") + ". Pages and private data are still never kept.")
        full = [z for z, i in (ac.get("zones") or {}).items() if i.get("full")]
        if full:
            add("autocache-full:" + ",".join(full), "warn", "Cloudflare cache rules are full",
                "%s uses all %d of its cache rules, so newly found static files cannot be added. Ask Claude which rules can be merged."
                % (" and ".join(full), (ac["zones"][full[0]].get("limit") or 10)))
        if now - ac.get("checked", 0) > 10 * 86400:
            add("autocache-old:%d" % (ac.get("checked", 0) // 86400), "info", "Cloudflare cache check is not running",
                "The automatic check last ran %s (it should run weekly). On the server: bash /opt/server-kit/setup.sh autocache" % _ago(ac.get("checked", 0)))
    # the server's own health
    rep = diag_server(light=True)
    m = rep.get("memory_mb") or {}
    if (rep.get("disk_gb") or {}).get("total") and rep["disk_gb"]["free"] < max(10, rep["disk_gb"]["total"] * 0.1):
        add("disk", "bad", "Disk almost full", "%s GB free of %s GB. Photos, documents and updates need room." % (rep["disk_gb"]["free"], rep["disk_gb"]["total"]))
    if m.get("available") is not None and m["available"] < 600:
        add("memory", "warn", "Memory is running low", "Only %d MB free right now; apps may slow down. It usually passes; if it stays, ask Claude." % m["available"])
    if m.get("swap_total") and m["swap_total"] - m.get("swap_free", 0) > 1024:
        add("swap", "warn", "The server is short of memory", "%d MB is parked in swap (disk), which is slow." % (m["swap_total"] - m["swap_free"]))
    if rep.get("load") and rep.get("cpus") and rep["load"][1] > rep["cpus"] * 2:
        add("load", "warn", "The server is very busy", "Load %.1f over the last 5 minutes on %d cores." % (rep["load"][1], rep["cpus"]))
    down = [c for c in rep.get("containers_not_up", []) if c not in st.get("ignore_containers", [])]
    if down:
        add("down:" + ",".join(sorted(down))[:70], "bad", "Not running: " + ", ".join(sorted(down)),
            "Restart its app in Umbrel (right-click the app > Restart). Ignore it if you stopped it on purpose.",
            [{"label": "Ignore " + ("these" if len(down) > 1 else "this"), "do": "ignore-containers", "arg": ",".join(down)}])
    if _run(["systemctl", "is-active", "fail2ban"], 3).strip() not in ("active", ""):
        add("fail2ban", "warn", "SSH protection is off", "fail2ban is not running, so password guessing is not blocked. Ask Claude.")
    # the off-site backup (kit 2.24): failed, or no fresh version for two nights
    try:
        ost = json.load(open(os.path.join(state, "offsite", "state.json")))
    except (OSError, ValueError):
        ost = None
    if ost and os.path.exists(os.path.join(os.environ.get("SERVER_KIT_SECRETS", "/root/.server-kit"), "offsite", "repo.json")):
        okt, fail = ost.get("last_ok", ""), ost.get("last_fail", "")
        bk = [{"label": "Open Harrbor backups", "tab": "offsite"}]
        if fail and fail > okt and not ost.get("running"):
            add("offsite-fail:" + fail[:13], "bad", "Off-site backup failed", (ost.get("error") or "The last backup did not finish.")[:220] + " Your older versions are safe.", bk)
        elif okt:
            try:
                age = now - (time.mktime(time.strptime(okt, "%Y-%m-%dT%H:%M:%SZ")) - time.timezone)
            except ValueError:
                age = 0
            if age > 50 * 3600:
                add("offsite-old:" + okt[:10], "warn", "No off-site backup for %d days" % (age // 86400), "The last one finished %s. Is the server's nightly job running?" % _ago(now - age), bk)
    # the AI Access Console left on
    if ai_console is not None:
        try:
            a = ai_console.status()
            if a.get("on"):
                add("ai-on:%d" % a.get("since", 0), "info", "Supercharge is on",
                    "It switches itself off at %s (in %d min)." % (time.strftime("%H:%M", time.localtime(a["until"])), a["left"] // 60),
                    [{"label": "Turn it off", "do": "ai-off"}, {"label": "Open AI agents", "tab": "ai"}])
        except Exception:
            pass
    return out

LIVE_STUDIO = ("server.py", "app_router.py", "ai_console.py", "supercharge.py", "install.sh", "README.md")


def live_studio_file(rel):
    """The running copy of a Studio file (umbrel-studio/<name>), when this server has one."""
    if not rel.startswith("umbrel-studio/"):
        return None
    name = rel[len("umbrel-studio/"):]
    if name in LIVE_STUDIO or (name.startswith("static/") and name[7:] in STATIC_FILES):
        p = os.path.join(BASE, name)
        return p if os.path.isfile(p) else None
    return None


MAINT_ACTIONS = {"check", "ubuntu", "reboot", "umbrel", "app", "snapshot", "restore"}
SNAP_ID = re.compile(r"^\d{8}-\d{6}$")
JOB_ID = re.compile(r"^job-\d{8}-\d{6}$")
MAX_KIT = 150 * 1024 * 1024


def maint(*args, timeout=60):
    """Run the kit's maintenance tool; returns (http code, parsed JSON)."""
    kit = kit_dir()
    tool = os.path.join(kit, "lib", "maintenance.py") if kit else ""
    if not tool or not os.path.isfile(tool):
        return 404, {"error": "updates need Server Kit 2.1 or newer on this server (Install a kit file, or run installer 2)"}
    try:
        p = subprocess.run([sys.executable, tool] + list(args), capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 504, {"error": "the server took too long to answer"}
    try:
        j = json.loads(p.stdout or "{}")
    except ValueError:
        return 500, {"error": (p.stderr or p.stdout or "no answer").strip()[-400:]}
    return (409 if isinstance(j, dict) and j.get("error") else 200), j


HARRBOR_OUT = os.environ.get("HARRBOR_STATE", "/var/lib/server-kit/harrbor")
HARRBOR_KEYS = os.environ.get("HARRBOR_KEYS", "/root/.server-kit/harrbor")
_BUNDLE_LOCK = threading.Lock()
_BUNDLE_REFRESHING = False


def _refresh_live_bundle_bg():
    global _BUNDLE_REFRESHING
    kit = kit_dir()
    tool = os.path.join(kit, "lib", "harrbor.py") if kit else ""
    try:
        if tool and os.path.isfile(tool):
            subprocess.run([sys.executable, tool, "bundle-manifest"], capture_output=True, text=True, timeout=180)
    except Exception:
        pass
    finally:
        with _BUNDLE_LOCK:
            _BUNDLE_REFRESHING = False


def ensure_live_bundle():
    """Return the current bundle-live.json bytes, triggering background regeneration if missing or > 15 min old."""
    global _BUNDLE_REFRESHING
    p = os.path.join(HARRBOR_OUT, "bundle-live.json")
    stale = True
    data = b"{}"
    try:
        if os.path.isfile(p):
            stale = (time.time() - os.path.getmtime(p)) > 900
            with open(p, "rb") as f:
                data = f.read() or b"{}"
    except OSError:
        pass
    if stale:
        start = False
        with _BUNDLE_LOCK:
            if not _BUNDLE_REFRESHING:
                _BUNDLE_REFRESHING = True
                start = True
        if start:
            threading.Thread(target=_refresh_live_bundle_bg, daemon=True).start()
    return data


def android_key_zip():
    """kit 2.30: the Android signing key, its password and how to use them, as one zip (Studio > Apps, with the PIN)."""
    import io
    import zipfile
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        for n in ("android.jks", "android.pass"):
            pth = os.path.join(HARRBOR_KEYS, n)
            if os.path.isfile(pth):
                z.write(pth, n)
        z.writestr("README.txt", "Harrbor for Android: signing key\n=================================\n\n"
                   "android.jks   the key store (alias: harrbor)\nandroid.pass  its password (store and key)\n\n"
                   "Android only installs an update over Harrbor if it is signed with this same key. Keep this zip\n"
                   "somewhere safe and private (a password manager that holds files, or an encrypted drive).\n\n"
                   "To put it on a new server: copy both files to /root/.server-kit/harrbor/ (chmod 600) before the\n"
                   "first Android build. The off-site backup also holds them (part \"Secrets\").\n")
    return buf.getvalue()


def harrbor(*args, timeout=30):
    """Run the kit's Harrbor tool (lib/harrbor.py); returns (http code, parsed JSON)."""
    kit = kit_dir()
    tool = os.path.join(kit, "lib", "harrbor.py") if kit else ""
    if not tool or not os.path.isfile(tool):
        return 404, {"error": "Harrbor needs Server Kit 2.13 or newer on this server (Updates > Install a kit file)"}
    try:
        p = subprocess.run([sys.executable, tool] + list(args), capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 504, {"error": "the server took too long to answer"}
    try:
        return 200, json.loads(p.stdout or "{}")
    except ValueError:
        return 500, {"error": (p.stderr or p.stdout or "no answer").strip()[-400:]}


def offsite(*args, timeout=60, stdin=None):
    """Run the kit's off-site backup tool (lib/offsite.py, kit 2.24); returns (http code, parsed JSON)."""
    kit = kit_dir()
    tool = os.path.join(kit, "lib", "offsite.py") if kit else ""
    if not tool or not os.path.isfile(tool):
        return 404, {"error": "off-site backups need Server Kit 2.24 or newer on this server"}
    try:
        p = subprocess.run([sys.executable, tool] + list(args), input=stdin, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 504, {"error": "the server took too long to answer"}
    try:
        return 200, json.loads((p.stdout or "{}").strip().splitlines()[-1])
    except (ValueError, IndexError):
        return 500, {"error": (p.stderr or p.stdout or "no answer").strip()[-400:]}


OFFSITE_RESTORE = {"running": False, "result": None, "at": 0}


def offsite_restore(version, folders):
    OFFSITE_RESTORE.update(running=True, result=None, at=time.time())
    try:
        code, j = offsite("restore-files", version, *folders, timeout=6 * 3600)
        OFFSITE_RESTORE["result"] = j
    finally:
        OFFSITE_RESTORE["running"] = False


_HB_MANIFEST = {"at": 0, "files": []}
APP_ICON_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{0,62}$")
APP_ICON_TYPES = {"image/svg+xml": ".svg", "image/png": ".png", "image/webp": ".webp", "image/jpeg": ".jpg"}
APP_ICON_EXTS = {v: k for k, v in APP_ICON_TYPES.items()}


def _app_icon_url(app_id):
    yml = os.path.join(UMBREL_DATA, "app-data", app_id, "umbrel-app.yml")
    try:
        text = open(yml, encoding="utf-8", errors="ignore").read()
        m = re.search(r'^icon:\s*"?([^\s"\n]+)"?', text, re.M)
        if m and re.match(r"^https?://", m.group(1), re.I):
            return m.group(1).strip()
    except OSError:
        pass
    return "https://getumbrel.github.io/umbrel-apps-gallery/%s/icon.svg" % app_id


def fetch_app_icon(app_id):
    """Return (bytes, content_type) for an Umbrel app icon, cached on disk under data/app-icons/."""
    if not APP_ICON_RE.match(app_id):
        return None, None
    os.makedirs(APP_ICONS, exist_ok=True)
    cached_path, cached_ctype = None, None
    for ext, ct in APP_ICON_EXTS.items():
        p = os.path.join(APP_ICONS, app_id + ext)
        if os.path.isfile(p):
            cached_path, cached_ctype = p, ct
            if time.time() - os.path.getmtime(p) < 7 * 86400:
                try:
                    return open(p, "rb").read(), ct
                except OSError:
                    pass
            break
    url = _app_icon_url(app_id)
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Umbrel-Studio/" + VERSION})
        with urllib.request.urlopen(req, timeout=10) as r:
            raw = r.read(2 * 1024 * 1024 + 1)
            if not raw or len(raw) > 2 * 1024 * 1024:
                raise ValueError("bad icon size")
            ct = (r.headers.get("Content-Type") or "").split(";", 1)[0].strip().lower()
            ext = APP_ICON_TYPES.get(ct)
            if not ext:
                if b"<svg" in raw[:512].lower():
                    ext, ct = ".svg", "image/svg+xml"
                elif raw[:8] == b"\x89PNG\r\n\x1a\n":
                    ext, ct = ".png", "image/png"
                elif raw[:4] == b"RIFF" and raw[8:12] == b"WEBP":
                    ext, ct = ".webp", "image/webp"
                elif raw[:3] == b"\xff\xd8\xff":
                    ext, ct = ".jpg", "image/jpeg"
                else:
                    raise ValueError("unsupported icon type")
            dest = os.path.join(APP_ICONS, app_id + ext)
            fd, tmp = tempfile.mkstemp(dir=APP_ICONS, prefix=".icon-")
            try:
                with os.fdopen(fd, "wb") as f:
                    f.write(raw)
                os.replace(tmp, dest)
            except BaseException:
                try:
                    os.unlink(tmp)
                except OSError:
                    pass
                raise
            return raw, ct
    except Exception:
        if cached_path:
            try:
                return open(cached_path, "rb").read(), cached_ctype
            except OSError:
                pass
    return None, None


def harrbor_manifest():
    """Every static file of Umbrel's dashboard, Studio media, and app icons so Harrbor apps run locally."""
    if time.time() - _HB_MANIFEST["at"] < 600 and _HB_MANIFEST["files"]:
        return _HB_MANIFEST["files"]
    files = []
    seen = set()

    def add(path):
        if path and path not in seen:
            seen.add(path)
            files.append(path)

    for root in ("/opt/umbreld/ui", "/opt/umbreld/source/ui/dist"):
        cmd = (
            "test -d '%s' && cd '%s' && find assets generated-tabler-icons fonts favicon locales/en.json "
            "-type f ! -path 'assets/onboarding/*' ! -path 'assets/whats-new/*' 2>/dev/null" % (root, root)
        )
        try:
            p = subprocess.run(["docker", "exec", os.environ.get("STUDIO_CONTAINER", "umbrel"), "sh", "-c", cmd],
                               capture_output=True, text=True, timeout=20)
        except (OSError, subprocess.TimeoutExpired):
            break
        if p.returncode == 0 and p.stdout.strip():
            for rel in p.stdout.splitlines():
                rel = rel.strip().lstrip("./")
                if rel and ".." not in rel and re.match(r"^[A-Za-z0-9_./@-]+$", rel):
                    add("/" + rel)
            break
    for f in ("/studio/studio.js", "/studio/studio.css", "/studio/sw.js", "/studio/manifest.webmanifest"):
        add(f)
    try:
        for name in sorted(os.listdir(MEDIA)):
            if MEDIA_NAME.match(name):
                add("/studio/media/" + name)
    except OSError:
        pass
    try:
        for app_id in sorted(os.listdir(os.path.join(UMBREL_DATA, "app-data"))):
            if APP_ICON_RE.match(app_id):
                add("/studio/api/app-icon/" + app_id)
    except OSError:
        pass
    _HB_MANIFEST.update(at=time.time(), files=files)
    return files


def harrbor_start(what):
    """Start a build in the background, outside Studio's own service (a Studio restart does not stop it)."""
    kit = kit_dir()
    tool = os.path.join(kit, "lib", "harrbor.py") if kit else ""
    if not tool or not os.path.isfile(tool):
        return False
    cmd = [sys.executable, tool, "build", what]
    if shutil.which("systemd-run") and not os.environ.get("SERVER_KIT_NO_SYSTEMD"):
        cmd = ["systemd-run", "--unit", "harrbor-build-%d" % int(time.time()), "--collect", "--quiet"] + cmd
    subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    return True


def stage_kit(raw):
    """Check an uploaded kit zip and unpack it to a fresh staging folder; returns (path, error)."""
    try:
        z = zipfile.ZipFile(io.BytesIO(raw))
    except zipfile.BadZipFile:
        return None, "that is not a zip file"
    names = z.namelist()
    total = 0
    for info in z.infolist():
        n = info.filename
        if not n.startswith("server-kit/") or n.startswith("/") or ".." in n.split("/") or "\\" in n:
            return None, "that zip is not a Server Kit (unexpected file %s)" % n[:80]
        if (info.external_attr >> 16) & 0o170000 == 0o120000:
            return None, "that zip contains links, which a kit never does"
        total += info.file_size
    if total > 400 * 1024 * 1024:
        return None, "that zip is too big to be a kit"
    for need in ("server-kit/setup.sh", "server-kit/umbrel-studio/server.py", "server-kit/umbrel-studio/install.sh"):
        if need not in names:
            return None, "that zip is not a Server Kit (no %s)" % need[11:]
    state = os.environ.get("SERVER_KIT_STATE", "/var/lib/server-kit")
    dest = os.path.join(state, "staging", time.strftime("%Y%m%d-%H%M%S"))
    os.makedirs(dest, mode=0o700, exist_ok=True)
    for info in z.infolist():
        target = os.path.join(dest, info.filename)
        if info.is_dir():
            os.makedirs(target, exist_ok=True)
            continue
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with z.open(info) as src, open(target, "wb") as dst:
            shutil.copyfileobj(src, dst)
        mode = (info.external_attr >> 16) & 0o777
        os.chmod(target, mode or 0o644)
    return dest, None


def kit_dir():
    for d in KIT_DIRS:
        if d and os.path.isfile(os.path.join(d, "setup.sh")) and os.path.isdir(os.path.join(d, "steps")):
            return d
    return None


SETUP_EXE_DIR = os.environ.get("SETUP_EXE_DIR", "/opt/server-kit-builds")


def setup_exe():
    """Harrbor-Setup-<kit>.exe (kit 2.28): built once per kit version by setup-windows/build.sh, then kept."""
    kit = kit_dir()
    if not kit or not os.path.isfile(os.path.join(kit, "setup-windows", "build.sh")):
        return None, "this kit has no Harrbor Setup (install kit 2.27 or newer)"
    kv = (kit_version() or "").split()[0]
    path = os.path.join(SETUP_EXE_DIR, "Harrbor-Setup-%s.exe" % re.sub(r"[^\w.\-]", "", kv))
    if not os.path.isfile(path):
        p = subprocess.run(["bash", os.path.join(kit, "setup-windows", "build.sh"), SETUP_EXE_DIR],
                           capture_output=True, text=True, timeout=600)
        if p.returncode == 2:
            return None, "build the Harrbor apps once first (Settings > Harrbor Apps): Harrbor Setup is made with the same tools"
        if p.returncode != 0 or not os.path.isfile(path):
            return None, "could not build Harrbor Setup: " + ((p.stdout + p.stderr).strip().splitlines() or ["no output"])[-1][:300]
    try:
        keep = os.path.basename(path)
        for fn in os.listdir(SETUP_EXE_DIR):
            if fn != keep and re.match(r"^Harrbor-Setup-.*\.exe$", fn):
                try:
                    os.remove(os.path.join(SETUP_EXE_DIR, fn))
                except OSError:
                    pass
    except OSError:
        pass
    return path, None


def kit_setting(name):
    """A value from the Server Kit's settings file (/etc/server-kit.conf), or ''."""
    try:
        for line in open("/etc/server-kit.conf", encoding="utf-8"):
            m = re.match(r'^\s*%s\s*=\s*"?([^"#\s]*)"?' % re.escape(name), line)
            if m:
                return m.group(1)
    except OSError:
        pass
    return ""


APP_LOGIN_PAGE = """<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width">
<title>Opening app</title><body style="font:16px system-ui;background:#111;color:#eee;display:grid;place-items:center;min-height:90vh;margin:0">
<p id=m style="max-width:30em;padding:24px;color:#ccc">Opening the app\u2026</p>
<script>
(function () {
  var q = new URLSearchParams(location.search), h = q.get("h") || "", r = q.get("r") || "/", m = document.getElementById("m"), t = "";
  try { t = localStorage.getItem("umbrel-auth-token") || ""; } catch (e) {}
  function say(html) { m.innerHTML = html; }
  if (!t) { say('Log in to your dashboard first, then open the app again. <a style="color:#9cf" target="_top" href="/">Go to the dashboard</a>'); return; }
  fetch("/studio/api/app-ticket?h=" + encodeURIComponent(h), { headers: { Authorization: "Bearer " + t }, credentials: "same-origin", cache: "no-store" })
    .then(function (res) { return res.json().then(function (j) { return [res.status, j]; }); })
    .then(function (x) {
      if (x[0] === 200 && x[1].ticket) location.replace("https://" + h + "/__studio_auth?t=" + encodeURIComponent(x[1].ticket) + "&r=" + encodeURIComponent(r));
      else if (x[0] === 401) say('Your dashboard login has expired. <a style="color:#9cf" target="_top" href="/">Log in</a>, then open the app again.');
      else say("Could not open the app: " + (x[1].error || x[0]));
    })
    .catch(function () { say("Could not reach the dashboard. Please try again."); });
})();
</script>"""

DEFAULT_CONFIG = {"version": 1, "wallpaper": {"managed": False, "images": [], "current": None, "rotate": 0}}

os.makedirs(MEDIA, exist_ok=True)


def atomic_write(path, data):
    d = os.path.dirname(path)
    fd, tmp = tempfile.mkstemp(dir=d, prefix=".tmp-")
    with os.fdopen(fd, "wb") as f:
        f.write(data)
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)


def load_config():
    try:
        with open(CONFIG, "rb") as f:
            return json.load(f)
    except Exception:
        return json.loads(json.dumps(DEFAULT_CONFIG))


# ------------------------------------------------------------------ saved backups (Studio > Backup)
# The server makes the backup file itself (the same file "Download backup" always made: settings plus every picture
# they use) and keeps the last BACKUP_KEEP of them, plus any marked "Keep". A summary of each is kept in index.json
# so the list does not have to open the (large) files.
BACKUPS = os.path.join(DATA, "backups")
BACKUP_KEEP = 10
BACKUP_NAME = re.compile(r"^umbrel-studio-backup-\d{8}-\d{6}(-\d+)?\.json$")
BACKUP_MEDIA = re.compile(r"[a-f0-9]{20}\.(?:jpg|png|webp|gif|svg|avif)")


def _backup_index():
    try:
        with open(os.path.join(BACKUPS, "index.json")) as f:
            j = json.load(f)
        return j if isinstance(j, dict) else {}
    except (OSError, ValueError):
        return {}


def _backup_index_save(idx):
    os.makedirs(BACKUPS, exist_ok=True)
    tmp = os.path.join(BACKUPS, "index.json.tmp")
    with open(tmp, "w") as f:
        json.dump(idx, f)
    os.replace(tmp, os.path.join(BACKUPS, "index.json"))


def backups_list():
    idx = _backup_index()
    names = [n for n in (os.listdir(BACKUPS) if os.path.isdir(BACKUPS) else []) if BACKUP_NAME.match(n)]
    out = []
    for n in names:
        m = dict(idx.get(n) or {})
        m["name"] = n
        m.setdefault("size", os.path.getsize(os.path.join(BACKUPS, n)))
        m.setdefault("made", time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(os.path.getmtime(os.path.join(BACKUPS, n)))))
        out.append(m)
    out.sort(key=_backup_order, reverse=True)
    return out


def _backup_order(m):
    # newest first: by the time in the name, then by the "-2", "-3" counter for several in the same second
    g = re.match(r"^umbrel-studio-backup-(\d{8}-\d{6})(?:-(\d+))?\.json$", m["name"])
    return (g.group(1), int(g.group(2) or 1)) if g else ("", 0)


def backups_prune():
    idx = _backup_index()
    loose = [m for m in backups_list() if not m.get("kept")]
    for m in loose[BACKUP_KEEP:]:
        try:
            os.remove(os.path.join(BACKUPS, m["name"]))
        except OSError:
            pass
        idx.pop(m["name"], None)
    for n in list(idx):
        if not os.path.exists(os.path.join(BACKUPS, n)):
            idx.pop(n)
    _backup_index_save(idx)


def setup_fingerprint(cfg=None):
    """A short fingerprint of the Studio setup (settings + which pictures): equal means nothing changed."""
    if cfg is None:
        with LOCK:
            cfg = load_config()
    return hashlib.sha1(json.dumps(cfg, sort_keys=True).encode()).hexdigest()[:16]


def backup_daily():
    """Once a day: a backup on the server when the setup changed since the newest one (so the 10 kept are
    10 different setups, not 10 copies of the same one). Runs in the background of the Studio service."""
    time.sleep(300)
    while True:
        try:
            newest = (backups_list() or [None])[0]
            age = time.time() - (os.path.getmtime(os.path.join(BACKUPS, newest["name"])) if newest else 0)
            if (not newest or age > 23 * 3600) and (not newest or newest.get("fp") != setup_fingerprint()):
                backup_make("daily")
        except Exception as e:
            sys.stderr.write("daily backup: %s\n" % e)
        time.sleep(3600)


def backup_make(note=""):
    """Write a backup of the current Studio setup on the server; returns its summary."""
    with LOCK:
        cfg = load_config()
    names = sorted(set(BACKUP_MEDIA.findall(json.dumps(cfg))))
    media = {}
    for n in names:
        path = os.path.join(MEDIA, n)
        if MEDIA_NAME.match(n) and os.path.isfile(path):
            with open(path, "rb") as fh:
                media[n] = base64.b64encode(fh.read()).decode()
    made = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    body = json.dumps({"kind": "umbrel-studio-backup", "format": 1, "studio": VERSION, "made": made, "config": cfg, "media": media})
    os.makedirs(BACKUPS, exist_ok=True)
    base = "umbrel-studio-backup-" + time.strftime("%Y%m%d-%H%M%S")
    same = [_backup_order({"name": n})[1] for n in os.listdir(BACKUPS) if n.startswith(base) and BACKUP_NAME.match(n)]
    name = "%s-%d.json" % (base, max(same) + 1) if same else base + ".json"
    tmp = os.path.join(BACKUPS, name + ".tmp")
    with open(tmp, "w") as f:
        f.write(body)
    os.replace(tmp, os.path.join(BACKUPS, name))
    wp = cfg.get("wallpaper") if isinstance(cfg.get("wallpaper"), dict) else {}
    meta = {"made": made, "size": len(body), "studio": VERSION, "note": str(note)[:80], "kept": False,
            "fp": setup_fingerprint(cfg),
            "wallpapers": len(wp.get("images") or []), "icons": len(cfg.get("icons") or {}),
            "themes": len(cfg.get("themes") or []), "pictures": len(media)}
    idx = _backup_index()
    idx[name] = meta
    _backup_index_save(idx)
    backups_prune()
    st = notices_state()
    st["backup_at"] = time.time()
    notices_save(st)
    meta = dict(meta)
    meta["name"] = name
    return meta


def logged_in(token, cookie=""):
    """Ask Umbrel itself whether this browser is logged in. Umbrel checks its own session cookie,
    so the browser's Cookie header is passed along together with the token. The token is still
    required: other websites cannot add it, so they cannot change Studio through your cookie."""
    if not token or len(token) > 4096 or len(cookie) > 16384:
        return False
    headers = {}
    if token:
        headers["Authorization"] = token
    if cookie:
        headers["Cookie"] = cookie
    req = urllib.request.Request(UMBREL + "/trpc/user.isLoggedIn", headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            return json.loads(r.read().decode()).get("result", {}).get("data") is True
    except Exception:
        return False


HB_TOKEN = re.compile(r"^[a-z0-9]{8,40}$")
HB_REPORTS = {}          # kit 2.18.14: token -> the Windows updater's latest step (in memory only)

class Handler(BaseHTTPRequestHandler):
    server_version = "UmbrelStudio/" + VERSION

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (self.address_string(), fmt % args))

    def send(self, code, body=b"", ctype="application/json; charset=utf-8", cache="no-store", extra=None):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", cache)
        self.send_header("X-Content-Type-Options", "nosniff")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def send_file(self, path, name):
        """A big file (the built apps), sent in pieces; versioned names, so browsers and Cloudflare may keep them."""
        try:
            size = os.path.getsize(path)
            f = open(path, "rb")
        except OSError:
            return self.send(404, {"error": "that build is no longer kept; download the current one"})
        with f:
            self.send_response(200)
            self.send_header("Content-Type", "application/vnd.android.package-archive" if name.endswith(".apk") else "application/octet-stream")
            self.send_header("Content-Length", str(size))
            self.send_header("Content-Disposition", 'attachment; filename="%s"' % name)
            self.send_header("Cache-Control", "public, max-age=31536000, immutable")
            self.end_headers()
            if self.command == "HEAD":
                return
            while True:
                b = f.read(1 << 20)
                if not b:
                    break
                self.wfile.write(b)

    def body(self, limit):
        n = int(self.headers.get("Content-Length") or 0)
        if n <= 0 or n > limit:
            return None
        return self.rfile.read(n)

    def app_list(self, force):
        """({"port": url}, [app info]) for this dashboard's host."""
        own = (self.headers.get("Host") or "").split(":")[0].lower()
        team = kit_setting("CLOUD_DOMAIN") or os.environ.get("STUDIO_CLOUD_DOMAIN", "")
        ports, apps = {}, []
        found = None
        try:    # the router keeps the list fresh in memory: asking it is instant, asking docker is not
            with urllib.request.urlopen("http://127.0.0.1:%d/__studio_router_apps" % app_router.PORT, timeout=2) as r:
                found = json.loads(r.read().decode())
        except Exception:
            found = None
        if not found:
            found = app_router.APPS.refresh(force=force)
        for a in sorted(found.values(), key=lambda x: x["id"]):
            url = "https://%s.%s/" % (a["id"], own)
            if a["id"] == "nextcloud" and team:
                url = "https://%s/" % team          # Nextcloud keeps its own domain
            if a["proxy_port"]:
                ports[str(a["proxy_port"])] = url
            apps.append({"id": a["id"], "port": a["proxy_port"], "url": url, "umbrelLogin": a["umbrel_login"]})
        return ports, apps

    def manifest(self):
        """The dashboard's identity when installed as an app (name, icon, colours, shortcuts), from Studio's settings."""
        own = (self.headers.get("Host") or "").split(":")[0].lower()
        with LOCK:
            cfg = load_config()
        ident = cfg.get("identity") if isinstance(cfg.get("identity"), dict) else {}
        default = (own.split(".")[0] or "Umbrel").capitalize()
        name = str(ident.get("name") or default)[:60]
        colour = str(ident.get("color") or "#000000")
        if not re.match(r"^#[0-9a-fA-F]{3,8}$", colour):
            colour = "#000000"
        icons = []
        icon = ident.get("icon")
        if isinstance(icon, str) and (icon.startswith("/studio/media/") or icon.startswith("/favicon/")):
            ext = icon.rsplit(".", 1)[-1].lower()
            mime = {"png": "image/png", "webp": "image/webp", "jpg": "image/jpeg", "jpeg": "image/jpeg", "svg": "image/svg+xml"}.get(ext, "image/png")
            icons.append({"src": icon, "sizes": "any" if ext == "svg" else "512x512", "type": mime, "purpose": "any"})
        icons += [{"src": "/favicon/android-chrome-192x192.png", "sizes": "192x192", "type": "image/png"},
                  {"src": "/favicon/android-chrome-512x512.png", "sizes": "512x512", "type": "image/png"}]
        return {
            "id": "/", "name": name, "short_name": str(ident.get("shortName") or name)[:20],
            "description": "Your Umbrel server", "start_url": "/", "scope": "/",
            # desktop apps (Chrome, Edge) may hand the title bar to the page; Studio then draws its own see-through bar
            "display": "standalone", "display_override": ["window-controls-overlay", "standalone", "minimal-ui"],
            "theme_color": colour, "background_color": colour, "icons": icons,
            "shortcuts": [{"name": "Files", "url": "/files/Home"},
                          {"name": "App Store", "url": "/app-store"},
                          {"name": "Settings", "url": "/settings"}],
        }

    def authed(self):
        if logged_in(self.headers.get("Authorization", ""), self.headers.get("Cookie", "")):
            return True
        self.send(401, {"error": "Please log in to Umbrel first."})
        return False

    def path_only(self):
        return self.path.split("?", 1)[0]

    def query(self):
        return urllib.parse.parse_qs(self.path.split("?", 1)[1] if "?" in self.path else "")

    # ---------------------------------------------------------------- AI Access Console
    def ai_who(self):
        """(how, name): ("login", ..) for a signed-in Umbrel browser, or (None, ''). Kit 2.26: no access key any more;
        AI agents come in through Umbrel's own MCP connection (supercharge.py in the app router)."""
        name = re.sub(r"[^\w .:()-]", "", self.headers.get("X-AI-Name", ""))[:40].strip()
        if logged_in(self.headers.get("Authorization", ""), self.headers.get("Cookie", "")):
            return "login", (name + " (signed in)") if name else "you (signed in)"
        return None, ""

    def ai_json(self):
        raw = self.body(1024 * 1024)
        try:
            j = json.loads(raw.decode()) if raw else {}
        except ValueError:
            j = None
        return j if isinstance(j, dict) else None

    def ai(self, method):
        if ai_console is None:
            return self.send(404, {"error": "the AI Access Console is not installed (ai_console.py missing)"})
        what = self.path_only()[len("/studio/api/ai/"):]
        how, who = self.ai_who()
        if not how:
            return self.send(401, {"error": "Sign in to the dashboard first. AI agents connect through Umbrel's AI agents (MCP) connection instead."})
        base = "https://%s/studio/api/ai" % re.sub(r"[^a-z0-9.:-]", "", (self.headers.get("Host") or "server").lower())
        try:
            if method == "GET" and what == "status":
                st = ai_console.status()
                st["server_ip"] = kit_setting("SERVER_IP")     # for the "forgot the PIN" instructions
                return self.send(200, st)
            if method == "GET" and what == "help":
                return self.send(200, ai_console.guide(), "text/plain; charset=utf-8")
            if method == "GET" and what == "guide-doc":        # kit 2.33: the guide for any AI (no secrets)
                import ai_guide
                ai_console.log(who, "guide for any AI downloaded", "")
                return self.send(200, ai_guide.build(kit_dir()).encode("utf-8"), "text/markdown; charset=utf-8", "no-store",
                                 {"Content-Disposition": 'attachment; filename="harrbor-server-guide-for-ai.md"'})
            if method == "GET" and what == "log":
                n = (self.query().get("n") or ["50"])[0]
                return self.send(200, {"log": ai_console.read_log(int(n) if n.isdigit() else 50)})
            if method == "POST" and what == "off":
                return self.send(200, ai_console.turn_off(who))
            if method == "POST" and what == "options":
                j = self.ai_json()
                if j is None:
                    return self.send(400, {"error": "bad request"})
                return self.send(200, ai_console.set_options(who, mcp=j.get("mcp"), terminal=j.get("terminal")))
            if method == "POST" and what in ("on", "pin"):
                j = self.ai_json()
                if j is None:
                    return self.send(400, {"error": "bad request"})
                if what == "on":
                    return self.send(200, ai_console.turn_on(str(j.get("pin", "")), j.get("minutes", 60), who))
                return self.send(200, ai_console.set_pin(str(j.get("new", "")), str(j.get("old", "") or ""), who))
            if method == "POST" and what == "android-key":     # kit 2.30: the signing key, with the PIN
                j = self.ai_json()
                if j is None:
                    return self.send(400, {"error": "bad request"})
                if not os.path.isfile(os.path.join(HARRBOR_KEYS, "android.jks")):
                    return self.send(404, {"error": "there is no Android signing key yet (it is made with the first Android build)"})
                ai_console.check_pin(str(j.get("pin", "")), who, "signing key downloaded")
                return self.send(200, android_key_zip(), "application/zip", "no-store",
                                 {"Content-Disposition": 'attachment; filename="harrbor-android-signing-key.zip"'})
            # everything else does things on the server: only while the console is on
            if not ai_console.is_on():
                return self.send(423, {"error": "Supercharge is off. Switch it on in Settings > AI agents (needs your PIN)."})
            if method == "POST" and what == "run":
                j = self.ai_json()
                if j is None:
                    return self.send(400, {"error": "send JSON like {\"cmd\": \"uptime\"}"})
                return self.send(200, ai_console.run(j.get("cmd"), who, j.get("timeout", 60), j.get("cwd") or None, bool(j.get("background"))))
            if method == "GET" and what == "job":
                q = self.query()
                return self.send(200, ai_console.job((q.get("id") or [""])[0], (q.get("from") or ["0"])[0]))
            if method == "POST" and what == "job/stop":
                j = self.ai_json() or {}
                return self.send(200, {"stopped": ai_console.kill_job(str(j.get("id", "")), who)})
            if what == "file":
                q = self.query()
                path = (q.get("path") or [""])[0]
                if method == "GET":
                    return self.send(200, ai_console.read_file(path, who), "application/octet-stream")
                if method == "PUT":
                    n = int(self.headers.get("Content-Length") or 0)
                    if n > ai_console.FILE_MAX:
                        return self.send(413, {"error": "over 50 MB"})
                    data = self.rfile.read(n) if n > 0 else b""
                    return self.send(200, ai_console.write_file(path, data, who, (q.get("mode") or [None])[0]))
        except ai_console.Refused as e:
            return self.send(e.code, {"error": str(e)})
        except Exception as e:   # report it instead of dropping the connection
            return self.send(500, {"error": "%s: %s" % (type(e).__name__, e)})
        return self.send(404, {"error": "unknown console address; GET /studio/api/ai/help lists them"})

    # ---------------------------------------------------------------- GET / HEAD
    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        p = self.path_only()
        if p.startswith("/studio/api/ai/"):
            return self.ai("GET")
        if p.startswith("/studio/") and p[8:] in STATIC_FILES:
            name = p[8:]
            try:
                data = open(os.path.join(STATIC, name), "rb").read()
            except OSError:
                return self.send(404, {"error": "missing"})
            etag = '"%s"' % hashlib.sha1(data).hexdigest()[:16]
            if self.headers.get("If-None-Match") == etag:
                self.send_response(304); self.send_header("ETag", etag); self.end_headers(); return
            extra = {"ETag": etag}
            if name == "sw.js":     # the worker lives under /studio/ but looks after the whole dashboard
                extra["Service-Worker-Allowed"] = "/"
            return self.send(200, data, STATIC_FILES[name], "no-cache", extra)
        if p.startswith("/studio/") and p[8:] in AWAKE:
            data, ctype = AWAKE[p[8:]]
            return self.send(200, data, ctype, "public, max-age=86400")
        if p == "/studio/manifest.webmanifest":
            return self.send(200, json.dumps(self.manifest(), indent=1).encode(), "application/manifest+json", "no-cache")
        if p == "/studio/app-login":
            return self.send(200, APP_LOGIN_PAGE, "text/html; charset=utf-8", "no-store",
                             {"Referrer-Policy": "no-referrer", "X-Frame-Options": "SAMEORIGIN"})   # app windows inside the dashboard
        if p == "/studio/api/app-ticket":
            if app_router is None:
                return self.send(404, {"error": "the app router is not installed"})
            if not self.authed():
                return
            want = (urllib.parse.parse_qs(self.path.split("?", 1)[1] if "?" in self.path else "").get("h") or [""])[0].lower()
            own = (self.headers.get("Host") or "").split(":")[0].lower()
            sub, _, rest = want.partition(".")
            if not own or rest != own or not LABEL.match(sub):
                return self.send(400, {"error": "not an app address of this dashboard"})
            return self.send(200, {"ticket": app_router.make_ticket(want)})
        if p == "/studio/api/apps":
            if app_router is None:
                return self.send(404, {"error": "the app router is not installed"})
            if not self.authed():
                return
            ports, apps = self.app_list(True)
            return self.send(200, {"ports": ports, "apps": apps})
        if p == "/studio/open":
            # a new tab sent here by Studio when it did not know an app's address yet (fresh phone, new app):
            # look the port up on the server and move on, so nothing depends on the dashboard tab staying awake
            q = urllib.parse.parse_qs(self.path.split("?", 1)[1] if "?" in self.path else "")
            port = (q.get("port") or [""])[0]
            rest = (q.get("path") or ["/"])[0]
            if not rest.startswith("/") or rest.startswith("//"):
                rest = "/"
            url = None
            if app_router is not None and port.isdigit():
                url = self.app_list(False)[0].get(port) or self.app_list(True)[0].get(port)
            if url:
                return self.send(302, b"", "text/plain", "no-store", {"Location": url.rstrip("/") + rest, "Referrer-Policy": "no-referrer"})
            page = ("<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'>"
                    "<title>App not found</title><body style='font:16px system-ui;background:#111;color:#eee;padding:2em'>"
                    "<p>No Umbrel app is using port %s right now.</p><p><a style='color:#ffd166' href='/'>Back to the dashboard</a></p>"
                    % (port if port.isdigit() else "?"))
            return self.send(404, page.encode(), "text/html; charset=utf-8", "no-store")
        if p == "/studio/api/setup-exe":
            if not self.authed():
                return
            path, err = setup_exe()
            if err:
                return self.send(404, {"error": err})
            with open(path, "rb") as f:
                data = f.read()
            return self.send(200, data, "application/octet-stream", "no-store",
                             {"Content-Disposition": 'attachment; filename="%s"' % os.path.basename(path)})
        # Harrbor (Studio > Apps): the update feed and the built apps are public, so installed apps can update
        # without a login; they only hold this dashboard's address
        if p == "/studio/harrbor/feed.json":
            try:
                with open(os.path.join(HARRBOR_OUT, "feed.json"), "rb") as f:
                    return self.send(200, f.read(), cache="no-store")
            except OSError:
                return self.send(404, {"error": "Harrbor has not been built on this server yet (Studio > Apps)"})
        if p == "/studio/harrbor/bundle.json":
            return self.send(200, ensure_live_bundle(), cache="no-cache")
        if p == "/studio/harrbor/update-now":
            # Harrbor for Windows watches for this request and starts its updater; the server only answers
            return self.send(204, b"", cache="no-store")
        if p == "/studio/harrbor/report":          # kit 2.18.14: how a Windows update is going (see do_POST)
            tok = (self.query().get("token") or [""])[0]
            if not HB_TOKEN.match(tok):
                return self.send(400, {"error": "bad token"})
            return self.send(200, HB_REPORTS.get(tok) or {"step": "none"})
        if p == "/studio/harrbor/icon.svg":            # Harrbor's own icon, for the preview in Studio > Apps
            kit = kit_dir()
            try:
                with open(os.path.join(kit or "", "harrbor", "icon.svg"), "rb") as f:
                    return self.send(200, f.read(), ctype="image/svg+xml", cache="max-age=3600")
            except OSError:
                return self.send(404, {"error": "no icon"})
        if re.match(r"^/studio/harrbor/icons/[a-z0-9-]{1,30}\.svg$", p):   # kit 2.18.7: the ready-made app icons
            try:
                with open(os.path.join(kit_dir() or "", "harrbor", "icons", p.rsplit("/", 1)[-1]), "rb") as f:
                    return self.send(200, f.read(), ctype="image/svg+xml", cache="max-age=86400")
            except OSError:
                return self.send(404, {"error": "no such icon"})
        if p.startswith("/studio/harrbor/files/"):
            name = p.rsplit("/", 1)[-1]
            if not re.match(r"^Harrbor-(Setup-)?\d+\.(apk|exe)$", name):
                return self.send(404, {"error": "no such file"})
            return self.send_file(os.path.join(HARRBOR_OUT, "work", "out", name), name)
        if p == "/studio/api/backups":
            if not self.authed():
                return
            return self.send(200, {"backups": backups_list(), "keep": BACKUP_KEEP})
        if p == "/studio/api/offsite":
            if not self.authed():
                return
            code, j = offsite("state", timeout=20)
            if code == 200:
                j["restore"] = dict(OFFSITE_RESTORE)
            return self.send(code, j)
        if p == "/studio/api/backups/file":
            if not self.authed():
                return
            name = (urllib.parse.parse_qs(self.path.split("?", 1)[1] if "?" in self.path else "").get("name") or [""])[0]
            if not BACKUP_NAME.match(name) or not os.path.isfile(os.path.join(BACKUPS, name)):
                return self.send(404, {"error": "that backup is no longer kept"})
            with open(os.path.join(BACKUPS, name), "rb") as f:
                return self.send(200, f.read(), extra={"Content-Disposition": 'attachment; filename="%s"' % name})
        if p == "/studio/api/harrbor/manifest":
            if not self.authed():
                return
            return self.send(200, {"files": harrbor_manifest()})
        if p == "/studio/api/harrbor/speedtest/ask":     # kit 2.33: the current "Run in my apps" request, if any
            if not self.authed():
                return
            a = load_json(SPEED_ASK, {})
            ok_ = isinstance(a, dict) and isinstance(a.get("id"), str) and time.time() - a.get("at", 0) < SPEED_ASK_TTL
            return self.send(200, {"ask": a if ok_ else None})
        if p == "/studio/api/harrbor/speedtest":         # kit 2.33: speed test results, newest last
            if not self.authed():
                return
            saved = load_json(SPEED_SAVED, [])
            return self.send(200, {"runs": speed_runs(), "saved": saved if isinstance(saved, list) else []})
        if p == "/studio/api/harrbor":
            if not self.authed():
                return
            if time.time() - _HB["at"] > 8 or _HB["code"] != 200:    # the Apps tab polls while a build runs
                _HB["code"], _HB["j"] = harrbor("state")
                _HB["at"] = time.time()
            return self.send(_HB["code"], _HB["j"])
        if p == "/studio/api/updates":
            if not self.authed():
                return
            code, j = maint("state")
            return self.send(code, j)
        if p in ("/studio/api/updates/lock", "/studio/api/updates/guard"):     # kit 2.29: version lock and update guard
            if not self.authed():
                return
            if p.endswith("/lock"):
                code, j = maint("lock")
            else:
                app = (urllib.parse.parse_qs(self.path.split("?", 1)[1] if "?" in self.path else "").get("app") or [""])[0]
                if not re.match(r"^[a-z0-9-]{1,60}$", app):
                    return self.send(400, {"error": "bad app id"})
                code, j = maint("guard", app)
            return self.send(code, j)
        if p == "/studio/api/updates/job":
            if not self.authed():
                return
            jid = (urllib.parse.parse_qs(self.path.split("?", 1)[1] if "?" in self.path else "").get("id") or [""])[0]
            if not JOB_ID.match(jid):
                return self.send(400, {"error": "bad job id"})
            code, j = maint("job", jid)
            return self.send(code, j)
        if p == "/studio/api/notices":
            if not self.authed():
                return
            return self.send(200, {"notices": notices_list(), "studio_files": studio_files()})
        if p == "/studio/api/notices/phone":
            key = (urllib.parse.parse_qs(self.path.split("?", 1)[1] if "?" in self.path else "").get("key") or [""])[0]
            if not phone_key_ok(key):
                return self.send(403, {"error": "unknown key"})
            return self.send(200, {"notices": [{k: n[k] for k in ("id", "level", "title", "text")} for n in notices_list()]})
        if p == "/studio/api/notices/phones":
            if not self.authed():
                return
            ph = notices_state().get("phones", {})
            return self.send(200, {"phones": [{"label": v.get("label", ""), "made": v.get("made", 0), "used": v.get("used", 0)} for v in ph.values()]})
        if p in ("/studio/api/diag/server", "/studio/api/diag/blob"):
            if not self.authed():
                return
            if p == "/studio/api/diag/server":
                return self.send(200, diag_server())
            try:
                kb = max(1, min(4096, int((self.query().get("kb") or ["256"])[0])))
            except ValueError:
                kb = 256
            return self.send(200, os.urandom(kb * 1024), "application/octet-stream", "no-store")
        if p == "/studio/api/health":
            return self.send(200, {"ok": True, "version": VERSION, "studio_files": studio_files()})
        if p == "/studio/api/config":
            with LOCK:
                return self.send(200, load_config())
        if p.startswith("/studio/api/app-icon/"):
            app_id = p[len("/studio/api/app-icon/"):]
            raw, ctype = fetch_app_icon(app_id)
            if raw is None:
                return self.send(404, {"error": "icon not found"})
            return self.send(200, raw, ctype, "public, max-age=604800, stale-while-revalidate=2592000",
                             {"Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; sandbox"})
        if p.startswith("/studio/media/"):
            name = p[len("/studio/media/"):]
            if not MEDIA_NAME.match(name):
                return self.send(404, {"error": "not found"})
            path = os.path.join(MEDIA, name)
            if not os.path.isfile(path):
                return self.send(404, {"error": "not found"})
            ext = name.rsplit(".", 1)[1]
            ctype = {v[1:]: k for k, v in IMAGE_TYPES.items()}.get(ext, "application/octet-stream")
            return self.send(200, open(path, "rb").read(), ctype, "public, max-age=31536000, immutable",
                             {"Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; sandbox"})
        return self.send(404, {"error": "not found"})

    # ---------------------------------------------------------------- changes
    def do_PUT(self):
        p = self.path_only()
        if p.startswith("/studio/api/ai/"):
            return self.ai("PUT")
        if p == "/studio/api/config":
            if not self.authed():
                return
            raw = self.body(MAX_CONFIG)
            try:
                cfg = json.loads(raw.decode()) if raw else None
            except Exception:
                cfg = None
            if not isinstance(cfg, dict):
                return self.send(400, {"error": "settings must be a JSON object"})
            with LOCK:
                atomic_write(CONFIG, json.dumps(cfg, indent=2).encode())
            return self.send(200, {"ok": True})
        if p.startswith("/studio/api/files/"):
            name = p[len("/studio/api/files/"):]
            if name not in STATIC_FILES:
                return self.send(404, {"error": "unknown file"})
            if not self.authed():
                return
            raw = self.body(MAX_STATIC)
            if not raw:
                return self.send(400, {"error": "empty or too large"})
            with LOCK:
                atomic_write(os.path.join(STATIC, name), raw)
            return self.send(200, {"ok": True, "bytes": len(raw)})
        return self.send(404, {"error": "not found"})

    def do_POST(self):
        p = self.path_only()
        if p == "/studio/harrbor/report":
            # kit 2.18.14: Harrbor's Windows updater says how an update is going (no login: it holds only a random
            # token the page made, a step and a line of text), so the page shows real progress and errors
            try:
                r = json.loads((self.body(4096) or b"{}").decode("utf-8", "replace"))
            except ValueError:
                return self.send(400, {"error": "bad report"})
            tok = str(r.get("token", ""))
            if not HB_TOKEN.match(tok):
                return self.send(400, {"error": "bad token"})
            step = str(r.get("step", ""))[:20]
            try:
                part = max(-1.0, min(1.0, float(r.get("part", -1))))
            except (TypeError, ValueError):
                part = -1.0
            rep = {"step": step, "text": str(r.get("text", ""))[:400], "part": part, "build": str(r.get("build", ""))[:20], "at": int(time.time())}
            HB_REPORTS[tok] = rep
            while len(HB_REPORTS) > 64:
                HB_REPORTS.pop(next(iter(HB_REPORTS)))
            if step != "progress":
                print("harrbor update %s: %s %s" % (tok[:6], step, rep["text"]), flush=True)
            return self.send(204, b"")
        if p.startswith("/studio/api/ai/"):
            return self.ai("POST")
        if p.startswith("/studio/api/offsite/"):
            if not self.authed():
                return
            raw = (self.body(65536) or b"{}").decode("utf-8", "replace")
            try:
                req = json.loads(raw or "{}")
            except ValueError:
                return self.send(400, {"error": "bad request"})
            what = p.rsplit("/", 1)[1]
            if what == "setup":     # the key, secret and password go straight to the tool on stdin, never to a log
                req.pop("local", None)
                code, j = offsite("setup", stdin=json.dumps(req), timeout=900)
                return self.send(code if code != 200 or j.get("ok") else 409, j)
            if what == "run":
                code, j = offsite("kick", "by hand", timeout=20)
                return self.send(code, j)
            if what == "versions":
                code, j = offsite("versions", timeout=300)
                return self.send(code, j)
            if what == "restore":
                ver, folders = str(req.get("version", "")), [str(f) for f in (req.get("folders") or [])][:20]
                if OFFSITE_RESTORE["running"]:
                    return self.send(409, {"error": "a restore is already running"})
                if not re.match(r"^[0-9a-f]{8,64}$", ver) or not folders:
                    return self.send(400, {"error": "pick a version and at least one folder"})
                threading.Thread(target=offsite_restore, args=(ver, folders), daemon=True).start()
                return self.send(200, {"ok": True, "started": True})
            if what == "forget":
                code, j = offsite("forget", timeout=30)
                return self.send(code, j)
            return self.send(404, {"error": "unknown"})
        if p in ("/studio/api/backups", "/studio/api/backups/act"):
            if not self.authed():
                return
            try:
                req = json.loads((self.body(65536) or b"{}").decode())
            except ValueError:
                req = {}
            if p == "/studio/api/backups":
                try:
                    m = backup_make(req.get("note", ""))
                    return self.send(200, {"backup": m})
                except OSError as e:
                    return self.send(500, {"error": "could not write the backup: %s" % e})
            name, act = str(req.get("name", "")), req.get("action")
            if not BACKUP_NAME.match(name) or not os.path.isfile(os.path.join(BACKUPS, name)):
                return self.send(404, {"error": "that backup is no longer kept"})
            idx = _backup_index()
            if act in ("keep", "unkeep"):
                idx.setdefault(name, {})["kept"] = act == "keep"
                _backup_index_save(idx)
                if act == "unkeep":
                    backups_prune()
            elif act == "delete":
                os.remove(os.path.join(BACKUPS, name))
                idx.pop(name, None)
                _backup_index_save(idx)
            else:
                return self.send(400, {"error": "action: keep, unkeep or delete"})
            return self.send(200, {"backups": backups_list(), "keep": BACKUP_KEEP})
        if p in ("/studio/api/harrbor/speedtest/save", "/studio/api/harrbor/speedtest/delete"):   # kit 2.33: benchmarks
            if not self.authed():
                return
            try:
                j = json.loads((self.body(16384) or b"{}").decode())
            except ValueError:
                j = None
            if not isinstance(j, dict):
                return self.send(400, {"error": "bad request"})
            with LOCK:
                saved = load_json(SPEED_SAVED, [])
                saved = saved if isinstance(saved, list) else []
                if p.endswith("/delete"):
                    left = [b for b in saved if not (isinstance(b, dict) and b.get("id") == j.get("id"))]
                    if len(left) == len(saved):
                        return self.send(404, {"error": "no such benchmark"})
                    save_json(SPEED_SAVED, left)
                    return self.send(200, {"ok": True, "saved": len(left)})
                name = j.get("name") if isinstance(j.get("name"), str) else ""
                ids = j.get("ids") if isinstance(j.get("ids"), list) else []
                runs = [r for r in speed_runs() if r.get("id") in ids]
                if not name.strip():
                    return self.send(400, {"error": "give the benchmark a name"})
                if not runs:
                    return self.send(400, {"error": "none of those runs exist (only the last 40 are kept)"})
                b = {"id": secrets.token_hex(5), "name": name.strip()[:60], "at": int(time.time()), "runs": runs}
                saved = (saved + [b])[-50:]
                save_json(SPEED_SAVED, saved)
            return self.send(200, {"ok": True, "benchmark": {"id": b["id"], "name": b["name"], "runs": len(runs)}})
        if p == "/studio/api/harrbor/speedtest/ask":     # kit 2.33: ask every open Harrbor app to run the speed test
            if not self.authed():
                return
            try:
                j = json.loads((self.body(4096) or b"{}").decode())
            except ValueError:
                j = {}
            j = j if isinstance(j, dict) else {}
            known = ("current", "low", "medium", "high", "max")      # kit 2.33: effect presets to run, and every menu or quick
            pr = [x for x in (j.get("presets") or []) if x in known] if isinstance(j.get("presets"), list) else []
            a = {"id": secrets.token_hex(6), "at": int(time.time()), "presets": pr or ["current"], "full": j.get("full") is not False}
            with LOCK:
                save_json(SPEED_ASK, a)
            return self.send(200, {"ask": a})
        if p == "/studio/api/harrbor/speedtest":         # kit 2.33: a speed test result from an app or browser
            if not self.authed():
                return
            try:
                r = json.loads((self.body(262144) or b"{}").decode())
            except ValueError:
                r = None
            if not isinstance(r, dict) or not isinstance(r.get("engine"), str):
                return self.send(400, {"error": "bad result"})
            keep = {k: r[k] for k in SPEED_KEYS if k in r and isinstance(r[k], (int, float, str)) and not isinstance(r[k], bool)}
            keep = {k: (v[:120] if isinstance(v, str) else v) for k, v in keep.items()}
            menus = r.get("menus")
            if isinstance(menus, list):      # kit 2.33: each menu on its own: {n: name, ms, fps, w (worst frame)}
                num = lambda v: v if isinstance(v, (int, float)) and not isinstance(v, bool) else None
                keep["menus"] = [{"n": m["n"][:90], "ms": num(m.get("ms")), "fps": num(m.get("fps")), "w": num(m.get("w"))}
                                 for m in menus[:160] if isinstance(m, dict) and isinstance(m.get("n"), str)]
            keep["at"] = int(time.time())
            keep["id"] = secrets.token_hex(5)
            with LOCK:
                runs = load_json(SPEED_FILE, [])
                runs = (runs if isinstance(runs, list) else [])[-39:] + [keep]
                save_json(SPEED_FILE, runs)
            return self.send(200, {"ok": True, "runs": len(runs)})
        if p in ("/studio/api/harrbor/build", "/studio/api/harrbor/settings"):
            if not self.authed():
                return
            try:
                req = json.loads((self.body(65536) or b"{}").decode())
            except ValueError:
                req = {}
            _HB["at"] = 0                      # what follows changes the state: ask afresh next time
            if p.endswith("/build"):
                what = str(req.get("what") or "all")
                if what not in ("android", "windows", "all"):
                    return self.send(400, {"error": "what: android, windows or all"})
                code, st = harrbor("state")
                if code == 200 and (st.get("state") or {}).get("running"):
                    return self.send(409, {"error": "a build is already running"})
                if not harrbor_start(what):
                    return self.send(404, {"error": "Harrbor needs Server Kit 2.13 or newer on this server"})
                return self.send(200, {"ok": True})
            pick = {k: req[k] for k in ("auto", "storage_mb", "name", "icon", "icon_bg", "engine") if k in req}
            if "engine" in pick and pick["engine"] not in ("gecko", "chromium"):
                return self.send(400, {"error": "engine: gecko or chromium"})
            if "icon" in pick:
                pick["media_dir"] = MEDIA          # the build reads the picture from Studio's media folder
            code, j = harrbor("settings", json.dumps(pick))
            return self.send(code, j)
        if p == "/studio/api/images":
            if not self.authed():
                return
            ctype = (self.headers.get("Content-Type") or "").split(";")[0].strip().lower()
            ext = IMAGE_TYPES.get(ctype)
            if not ext:
                return self.send(415, {"error": "only JPEG, PNG, WebP, GIF, AVIF or SVG images"})
            raw = self.body(MAX_IMAGE)
            if not raw:
                return self.send(413, {"error": "image is empty or larger than 30 MB"})
            name = hashlib.sha256(raw).hexdigest()[:20] + ext
            path = os.path.join(MEDIA, name)
            if not os.path.exists(path):
                atomic_write(path, raw)
            return self.send(200, {"ok": True, "name": name, "url": "/studio/media/" + name, "bytes": len(raw)})
        if p == "/studio/api/notices/phones":
            if not self.authed():
                return
            try:
                req = json.loads(self.body(4096) or b"{}")
            except ValueError:
                return self.send(400, {"error": "bad request"})
            return self.send(200, {"key": phone_key_new(req.get("label") or "phone")})
        if p == "/studio/api/notices/act":
            if not self.authed():
                return
            try:
                req = json.loads(self.body(4096) or b"{}")
            except ValueError:
                return self.send(400, {"error": "bad request"})
            act, nid = str(req.get("action", "")), str(req.get("id", ""))
            with LOCK:
                st = notices_state()
                if act in ("later", "hide"):
                    if not NOTICE_ID.match(nid):
                        return self.send(400, {"error": "bad notice"})
                    st["snooze"][nid] = time.time() + (86400 if act == "later" else 3650 * 86400)
                elif act == "mark" and req.get("what") == "backup":
                    st["backup_at"] = time.time()
                elif act == "ignore-containers":
                    names = [n for n in str(req.get("arg", "")).split(",") if re.match(r"^[A-Za-z0-9_.-]{1,80}$", n)]
                    st["ignore_containers"] = sorted(set(st.get("ignore_containers", [])) | set(names))
                elif act == "ai-off" and ai_console is not None:
                    ai_console.turn_off("Studio notice", reason="turned off from a notice")
                else:
                    return self.send(400, {"error": "unknown action"})
                notices_save(st)
            return self.send(200, {"ok": True})
        if p == "/studio/api/diag/echo":
            if not self.authed():
                return
            t = time.time()
            n = int(self.headers.get("Content-Length") or 0)
            if n <= 0 or n > DIAG_MAX:
                return self.send(413, {"error": "send 1 byte to 4 MB"})
            got = 0
            while got < n:
                chunk = self.rfile.read(min(65536, n - got))
                if not chunk:
                    break
                got += len(chunk)
            return self.send(200, {"bytes": got, "server_ms": round((time.time() - t) * 1000, 1)})
        if p == "/studio/api/updates/kit":
            if not self.authed():
                return
            raw = self.body(MAX_KIT)
            if not raw:
                return self.send(413, {"error": "the file is empty or bigger than 150 MB"})
            dest, err = stage_kit(raw)
            if err:
                return self.send(400, {"error": err})
            code, j = maint("start", "kit", dest)
            if code != 200:
                shutil.rmtree(dest, ignore_errors=True)
            return self.send(code, j)
        if p.startswith("/studio/api/updates/"):
            if not self.authed():
                return
            try:
                req = json.loads(self.body(64 * 1024) or b"{}")
            except ValueError:
                return self.send(400, {"error": "bad request"})
            what = p[len("/studio/api/updates/"):]
            if what == "run":
                action, arg = str(req.get("action", "")), str(req.get("arg", "") or "")
                if action not in MAINT_ACTIONS:
                    return self.send(400, {"error": "unknown action"})
                if action == "app" and not re.match(r"^[a-z0-9-]{1,60}$", arg):
                    return self.send(400, {"error": "bad app id"})
                if action == "restore" and not SNAP_ID.match(arg):
                    return self.send(400, {"error": "bad saved version"})
                if action == "snapshot":
                    arg = re.sub(r"[^\w .,:()'-]", "", arg)[:60]
                if action not in ("app", "restore", "snapshot"):
                    arg = ""
                code, j = maint(*(["start", action] + ([arg] if arg else [])))
                return self.send(code, j)
            if what in ("keep", "delete"):
                sid = str(req.get("id", ""))
                if not SNAP_ID.match(sid):
                    return self.send(400, {"error": "bad saved version"})
                code, j = maint(*(["keep", sid, "on" if req.get("on") else "off"] if what == "keep" else ["delete", sid]))
                return self.send(code, j)
        return self.send(404, {"error": "not found"})

    def do_DELETE(self):
        p = self.path_only()
        if p == "/studio/api/notices/phones":
            if not self.authed():
                return
            with LOCK:
                st = notices_state()
                st["phones"] = {}
                notices_save(st)
            return self.send(200, {"ok": True})
        if p.startswith("/studio/api/images/"):
            name = p[len("/studio/api/images/"):]
            if not MEDIA_NAME.match(name):
                return self.send(404, {"error": "not found"})
            if not self.authed():
                return
            try:
                os.remove(os.path.join(MEDIA, name))
            except FileNotFoundError:
                pass
            return self.send(200, {"ok": True})
        return self.send(404, {"error": "not found"})


def ai_timer():
    """Switches the AI Access Console off when its time is up (and stops what it runs), even if nobody is looking."""
    while True:
        time.sleep(20)
        try:
            ai_console.status()
        except Exception:
            pass


if __name__ == "__main__":
    if ai_console is not None:
        threading.Thread(target=ai_timer, daemon=True).start()
    threading.Thread(target=backup_daily, daemon=True).start()
    ThreadingHTTPServer.request_queue_size = 64     # bursts (a phone fetching many pictures at once) wait instead of failing
    ThreadingHTTPServer.daemon_threads = True
    httpd = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    print("Umbrel Studio %s listening on port %d, data in %s" % (VERSION, PORT, DATA), flush=True)
    httpd.serve_forever()
