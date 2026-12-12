#!/usr/bin/env python3
"""Harrbor: builds the Harrbor apps (Windows installer and Android app) on this server and publishes them.

Harrbor is a small app that shows this server's dashboard in a bundled browser engine (Gecko, Firefox's
engine, for now). Studio > Apps starts builds and offers the downloads; the installed apps read the update
feed and update themselves.

    harrbor.py state                     everything Studio shows (JSON)
    harrbor.py build android|windows|all build now (one at a time; the log is in state)
    harrbor.py check                     rebuild if Firefox released a new engine or Harrbor itself changed
                                         (run by cron every 6 hours while automatic rebuilds are on)
    harrbor.py settings '{"auto": true, "storage_mb": 5000}'

Files: /var/lib/server-kit/harrbor (state, log, feed, built apps, build cache); signing keys in
/root/.server-kit/harrbor (never in any download: keep a copy, Android only accepts updates signed with
the same key). The builder is a Docker image (harrbor-builder, about 3 GB) kept between builds.

Engines are plugged in through ENGINES below: an engine says what its newest version is and what the
Android build depends on; harrbor/build.sh does the packaging. Swapping engines = adding an entry there
and its packaging steps.
"""
import fcntl
import hashlib
import base64
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

VERSION = "2.38.0"          # the kit's version: every part of the kit carries the same one (tools/set-version.py)
KIT = os.environ.get("HARRBOR_KIT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(KIT, "harrbor")
STATE_DIR = os.environ.get("HARRBOR_STATE", "/var/lib/server-kit/harrbor")
KEYS = os.environ.get("HARRBOR_KEYS", "/root/.server-kit/harrbor")
CONF = os.environ.get("SERVER_KIT_CONF", "/etc/server-kit.conf")
WORK = os.path.join(STATE_DIR, "work")
OUT = os.path.join(WORK, "out")
STATE = os.path.join(STATE_DIR, "state.json")
SETTINGS = os.path.join(STATE_DIR, "settings.json")
FEED = os.path.join(STATE_DIR, "feed.json")
LOG = os.path.join(STATE_DIR, "log.txt")
LOCK = os.path.join(STATE_DIR, "build.lock")
CRON = "/etc/cron.d/harrbor"
IMAGE = "harrbor-builder"
DEFAULTS = {"auto": True, "storage_mb": 5000, "engine": "gecko", "name": "Harrbor", "icon": "", "icon_bg": "", "media_dir": ""}
NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 ._-]{0,29}$")
MEDIA_RE = re.compile(r"^[a-f0-9]{20}\.(png|webp|svg|jpg)$")
BG_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
PRESET_RE = re.compile(r"^preset:([a-z0-9-]{1,30})$")    # kit 2.18.7: a ready-made icon from harrbor/icons/
# Android build tools (raise when GeckoView needs newer ones)
AGP, COMPILE_SDK, COMPILE_SDK_MINOR, TARGET_SDK, GRADLE = "9.5.3", "37", "2", "36", "9.9.3"


def _get(url, timeout=20, tries=3):
    req = urllib.request.Request(url, headers={"User-Agent": "harrbor-builder"})
    for n in range(tries):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read().decode()
        except OSError:
            if n == tries - 1:
                raise
            time.sleep(3 * (n + 1))


class Gecko:
    """Firefox's engine: GeckoView (Mozilla's library for apps) on Android, a private Firefox on Windows."""
    name = "Gecko"

    @staticmethod
    def latest():
        """{"engine": "161.0", "android": "161.0.2026..."} (regular Firefox releases)."""
        ff = json.loads(_get("https://product-details.mozilla.org/1.0/firefox_versions.json"))["LATEST_FIREFOX_VERSION"]
        meta = _get("https://maven.mozilla.org/maven2/org/mozilla/geckoview/geckoview/maven-metadata.xml")
        versions = re.findall(r"<version>([0-9.]+)</version>", meta)
        major = ff.split(".")[0]
        same = [v for v in versions if v.split(".")[0] == major]
        gv = (same or versions)[-1] if versions else ""
        rel = re.search(r"<release>([0-9.]+)</release>", meta)
        if rel and rel.group(1).split(".")[0] == major:
            gv = rel.group(1)
        return {"engine": ff, "android": gv}

    @staticmethod
    def label(latest):
        return "Firefox %s (GeckoView %s on Android)" % (latest["engine"], latest["android"])


class Chromium:
    """Kit 2.33: Chromium. Windows: Electron (Chromium and a small app runtime, bundled in the app). Android: the
    phone's own Android System WebView, which is Chromium and kept up to date by Google Play (no maintained library
    bundles Chromium inside an Android app the way GeckoView bundles Gecko)."""
    name = "Chromium"

    @staticmethod
    def latest():
        """{"engine": "41.2.0" (Electron, Windows), "android": "system"}."""
        v = json.loads(_get("https://registry.npmjs.org/electron/latest"))["version"]
        if not re.match(r"^\d+\.\d+\.\d+$", v):
            raise RuntimeError("unexpected Electron version %r" % v)
        return {"engine": v, "android": "system"}

    @staticmethod
    def label(latest):
        return "Chromium (Electron %s on Windows; Android System WebView)" % latest["engine"]


ENGINES = {"gecko": Gecko, "chromium": Chromium}
ENGINE_LABELS = {"gecko": "Firefox (Gecko)", "chromium": "Chromium"}


# ------------------------------------------------------------------ state
def load(path, default):
    try:
        with open(path) as f:
            v = json.load(f)
        return v if isinstance(v, type(default)) else default
    except (OSError, ValueError):
        return default


def save(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=1)
    os.replace(tmp, path)


def settings():
    s = dict(DEFAULTS)
    s.update(load(SETTINGS, {}))
    return s


def conf():
    out = {}
    try:
        for line in open(CONF):
            m = re.match(r'^([A-Z_][A-Z0-9_]*)=(?:"([^"]*)"|([^\s#]*))', line.strip())
            if m:
                out[m.group(1)] = m.group(2) if m.group(2) is not None else m.group(3)
    except OSError:
        pass
    return out


def kit_version():
    try:
        m = re.search(r'KIT_VERSION="([0-9.]+)', open(os.path.join(KIT, "setup.sh")).read())
        return m.group(1) if m else "0.0.0"
    except OSError:
        return "0.0.0"


def src_hash():
    """Fingerprint of Harrbor's own files: a kit that changes them makes the next check rebuild."""
    h = hashlib.sha1()
    for root, dirs, files in os.walk(SRC):
        dirs.sort()
        for n in sorted(files):
            p = os.path.join(root, n)
            h.update(os.path.relpath(p, SRC).encode())
            with open(p, "rb") as f:
                h.update(f.read())
    return h.hexdigest()[:12]


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def building():
    """The running build's info, or None (the lock is held while a build runs)."""
    try:
        fd = os.open(LOCK, os.O_RDWR | os.O_CREAT, 0o600)
    except OSError:
        return None
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fcntl.flock(fd, fcntl.LOCK_UN)
        return None
    except OSError:
        return load(STATE, {}).get("running") or {"what": "?"}
    finally:
        os.close(fd)


def ensure_cron():
    try:        # kit 2.15: the kit's one timer (lib/jobs.py)
        sys.path.insert(0, os.path.join(KIT, "lib"))
        import jobs
        jobs.add("harrbor", 360, "python3 %s check" % os.path.join(KIT, "lib", "harrbor.py"),
                 "rebuild the Harrbor apps when Firefox or Harrbor changes", CRON)
        return
    except Exception:
        pass
    finally:
        sys.path.pop(0)
    want = "23 */6 * * * root python3 %s check >/dev/null 2>&1\n" % os.path.join(KIT, "lib", "harrbor.py")
    body = "# Harrbor: rebuild the apps when Firefox releases a new engine or Harrbor changes (Studio > Apps)\n" + want
    try:
        if not os.path.exists(os.path.dirname(CRON)):
            return
        if not os.path.exists(CRON) or open(CRON).read() != body:
            with open(CRON, "w") as f:
                f.write(body)
            os.chmod(CRON, 0o644)
    except OSError:
        pass


def feed_for(st, c, s):
    dash = c.get("DASH_DOMAIN", "")
    hosts = ",".join(h for h in (dash, c.get("CLOUD_DOMAIN", ""), c.get("OFFICE_HOST", "")) if h)
    feed = {"name": s.get("name") or "Harrbor", "dashboard": "https://%s/" % dash, "hosts": hosts,
            "feed": "https://%s/studio/harrbor/feed.json" % dash, "storage_mb": s["storage_mb"],
            "engine": st.get("engine_name", "Gecko") + " " + st.get("engine_version", "")}
    for plat in ("android", "windows"):
        b = st.get(plat)
        if b:
            feed[plat] = {"build": b["build"], "version": b["version"], "sha256": b["sha256"], "size": b["size"],
                          "url": "https://%s/studio/harrbor/files/%s" % (dash, b["file"])}
    return feed


def make_icon(s, path):
    """The apps' icon (kit 2.17): Studio's picture (or Harrbor's own) on the chosen colour, as one SVG."""
    pic, mime = None, "image/svg+xml"
    pm = PRESET_RE.match(s.get("icon") or "")
    if pm:                                      # a ready-made icon carries its own background
        f = os.path.join(SRC, "icons", pm.group(1) + ".svg")
        if os.path.isfile(f):
            body = open(f).read().replace('viewBox="0 0 512 512">', 'viewBox="0 0 512 512"><!-- harrbor-made -->', 1)
            with open(path, "w") as g:
                g.write(body)
            return
    if s.get("icon") and s.get("media_dir"):
        f = os.path.join(s["media_dir"], s["icon"])
        if os.path.isfile(f):
            pic = open(f, "rb").read()
            mime = {"png": "image/png", "webp": "image/webp", "svg": "image/svg+xml", "jpg": "image/jpeg"}[s["icon"].rsplit(".", 1)[1]]
    bg = s.get("icon_bg") or ""
    if pic is None and not bg:
        if os.path.exists(path) and b"harrbor-made" not in open(path, "rb").read(300):
            return                              # a hand-made icon.svg in the work folder stays (older kits)
        with open(os.path.join(SRC, "icon.svg"), "rb") as f, open(path, "wb") as g:
            g.write(f.read())
        return
    if pic is None:
        pic = open(os.path.join(SRC, "icon.svg"), "rb").read()
    data = base64.b64encode(pic).decode()
    pad = 72 if bg else 0
    svg = ('<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 512 512"><!-- harrbor-made -->' +
           ('<rect width="512" height="512" rx="112" fill="%s"/>' % bg if bg else "") +
           '<image x="%d" y="%d" width="%d" height="%d" preserveAspectRatio="xMidYMid meet" xlink:href="data:%s;base64,%s"/></svg>' % (pad, pad, 512 - 2 * pad, 512 - 2 * pad, mime, data))
    with open(path, "w") as g:
        g.write(svg)


def write_feed():
    st, c, s = load(STATE, {}), conf(), settings()
    save(FEED, feed_for(st, c, s))


# ------------------------------------------------------------------ kit 2.35: built-in files ("ships")
# Each build carries the dashboard's own files (Umbrel's UI, Studio's files and pictures) and the personal apps' UI
# (Immich, Foto Scale), so Harrbor draws them from the device instead of waiting for the server. Layout:
# bundle/bundle.json (what is inside) + bundle/f/<h> (each file once, named by the first 16 hex of its sha256).
# bundle-live.json (public: /studio/harrbor/bundle.json) lists what the server has now for the files whose names do
# not change with their content, so the apps only use a built-in copy that still matches.
BUNDLE_LIVE = os.path.join(STATE_DIR, "bundle-live.json")
STUDIO_HOME = os.environ.get("STUDIO_HOME", "/opt/umbrel-studio")
UMBREL_UI = "/opt/umbreld/ui"
APP_SHELLS = [      # (kind, container name pattern, folder in the container, URL prefix, page served at "/")
    ("immich", r"^immich[_-]server[_-]1$", "/build/www", "", "index.html"),
    ("howlesh-foto-scale", r"^howlesh-foto-scale[_-]web[_-]1$", "/app/fotoscale/static", "static/", "index.html"),
]
IMMUTABLE_RES = [re.compile(r"^dash/assets/.+-[A-Za-z0-9_-]{8}\.[a-z0-9]+$"), re.compile(r"^dash/studio/media/[a-f0-9]{20}\."),
                 re.compile(r"^immich/_app/immutable/")]
MIMES = {"js": "text/javascript", "mjs": "text/javascript", "css": "text/css", "html": "text/html; charset=utf-8",
         "json": "application/json", "webmanifest": "application/manifest+json", "svg": "image/svg+xml", "png": "image/png",
         "jpg": "image/jpeg", "jpeg": "image/jpeg", "webp": "image/webp", "avif": "image/avif", "gif": "image/gif",
         "ico": "image/x-icon", "woff": "font/woff", "woff2": "font/woff2", "ttf": "font/ttf", "txt": "text/plain",
         "wasm": "application/wasm"}


def classify(key):
    """True for files whose name changes with their content (a built-in copy is always right)."""
    return any(r.match(key) for r in IMMUTABLE_RES)


def mime_of(path):
    ext = path.rsplit("/", 1)[-1].rsplit(".", 1)[-1].lower() if "." in path.rsplit("/", 1)[-1] else ""
    return MIMES.get(ext, "application/octet-stream")


def _dotted(rel):
    return any(part.startswith(".") for part in rel.split("/"))


def exclude_umbrel(rel):
    return _dotted(rel) or rel == "index.html.studio-orig" or rel.startswith(("assets/onboarding/", "assets/whats-new/")) \
        or rel.endswith((".gz", ".br"))


def exclude_app(rel):
    return _dotted(rel) or rel.endswith((".gz", ".br")) or rel == "service-worker.js"


def exclude_none(rel):
    return _dotted(rel)


def entries_for(kind, hashes, prefix="", exclude_fn=exclude_none, fb_name=None, sv=False, rename=None):
    """{"<kind>/<path>": entry} for one source. hashes: {relpath: (sha16, size)}. The fb_name file becomes "<kind>/"
    (served only offline); rename(rel) may give a file another URL path (app icons)."""
    out = {}
    for rel in sorted(hashes):
        if exclude_fn(rel):
            continue
        h, size = hashes[rel]
        if fb_name and rel == fb_name:
            out[kind + "/"] = {"h": h, "t": "text/html; charset=utf-8", "s": size, "fb": 1}
            continue
        path = rename(rel) if rename else prefix + rel
        if not path:
            continue
        key = kind + "/" + path
        e = {"h": h, "t": mime_of(rel), "s": size}
        if sv:
            e["sv"] = 1
        elif classify(key):
            e["i"] = 1
        out[key] = e
    return out


def _sha16_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()[:16]


def hash_tree_local(root):
    """{relpath: (sha16, size)} for every file under root (relpaths with /)."""
    out = {}
    if not os.path.isdir(root):
        return out
    for d, dirs, files in os.walk(root):
        dirs.sort()
        for n in sorted(files):
            p = os.path.join(d, n)
            if os.path.isfile(p) and not os.path.islink(p):
                out[os.path.relpath(p, root).replace(os.sep, "/")] = (_sha16_file(p), os.path.getsize(p))
    return out


def hash_tree_container(container, root):
    """{relpath: (sha16, 0)} for the files in a container's folder, hashed inside it (nothing copied)."""
    r = subprocess.run(["docker", "exec", container, "sh", "-c", "cd '%s' && find . -type f -print0 | xargs -0 sha256sum" % root],
                       capture_output=True, text=True, timeout=180)
    if r.returncode != 0:
        raise RuntimeError("could not read %s in %s: %s" % (root, container, (r.stderr or "").strip()[:200]))
    out = {}
    for line in r.stdout.splitlines():
        m = re.match(r"^([0-9a-f]{64})\s+\*?\./(.+)$", line)
        if m:
            out[m.group(2)] = (m.group(1)[:16], 0)
    return out


def containers():
    try:
        r = subprocess.run(["docker", "ps", "--format", "{{.Names}}"], capture_output=True, text=True, timeout=30)
        return [x.strip() for x in r.stdout.splitlines() if x.strip()]
    except (OSError, subprocess.TimeoutExpired):
        return []


def find_container(pattern, names=None):
    for n in (names if names is not None else containers()):
        if re.match(pattern, n):
            return n
    return None


def studio_v_of(index_html):
    m = re.search(r"studio\.js\?v=([0-9a-f]+)", index_html or "")
    return m.group(1) if m else ""


def bundle_key(umbrel_index, immich_version, foto_hashes):
    """Changes when Umbrel or one of the apps changes their files (not when only Studio changes)."""
    h = hashlib.sha256()
    h.update((umbrel_index or "").encode())
    h.update(b"\0" + (immich_version or "").encode())
    for rel in sorted(foto_hashes or {}):
        h.update(("\0%s=%s" % (rel, foto_hashes[rel][0])).encode())
    return h.hexdigest()[:16]


def stale_ok(entry, key, live, query_v, studio_v, offline=False, navigation=False):
    """Whether a built-in file may answer (the same rule as the apps' bundle.js and Bundle.java)."""
    if not entry:
        return False
    if entry.get("fb"):
        return bool(offline and navigation)
    if entry.get("sv"):
        return bool(query_v) and query_v == studio_v
    if entry.get("i"):
        return True
    if not live or not isinstance(live.get("files"), dict):
        return True
    le = live["files"].get(key)
    return bool(le) and le.get("h") == entry.get("h")


def _docker_cp(container, src, dest):
    """Copies a container folder into dest (the folder's own name is dropped)."""
    os.makedirs(dest, exist_ok=True)
    p1 = subprocess.Popen(["docker", "cp", "%s:%s" % (container, src), "-"], stdout=subprocess.PIPE)
    p2 = subprocess.run(["tar", "-x", "-C", dest, "--strip-components=1"], stdin=p1.stdout, capture_output=True)
    p1.stdout.close()
    if p1.wait() != 0 or p2.returncode != 0:
        raise RuntimeError("could not copy %s from %s" % (src, container))


def _studio_sources(home):
    """(kind, dir, prefix, exclude, fb, sv, rename) for Studio's own files on this server."""
    def icon_name(rel):
        if "/" in rel or rel.startswith("."):
            return None
        base = rel.rsplit(".", 1)[0]
        return "studio/api/app-icon/" + base if re.match(r"^[a-z0-9._-]{1,60}$", base) else None
    static = os.path.join(home, "static")
    return [("dash", static, "studio/", lambda r: _dotted(r) or r not in ("studio.js", "studio.css", "sw.js"), None, True, None),
            ("dash", os.path.join(home, "data", "media"), "studio/media/", exclude_none, None, False, None),
            ("dash", os.path.join(home, "data", "app-icons"), "", exclude_none, None, False, icon_name)]


def collect_from(sources, dest, meta):
    """Builds a bundle in dest from local folders. sources: [(kind, dir, prefix, exclude_fn, fb_name, sv, rename)].
    meta: extra fields for bundle.json (dash, studio_v, key, hosts). Returns {"files", "bytes", "blobs"}."""
    import shutil
    blobs = os.path.join(dest, "f")
    os.makedirs(blobs, exist_ok=True)
    files, total = {}, 0
    for kind, d, prefix, excl, fb, sv, rename in sources:
        hashes = hash_tree_local(d)
        ents = entries_for(kind, hashes, prefix, excl, fb, sv, rename)
        by_h = {h: rel for rel, (h, _s) in hashes.items()}
        for key, e in ents.items():
            target = os.path.join(blobs, e["h"])
            if not os.path.exists(target):
                shutil.copyfile(os.path.join(d, by_h[e["h"]]), target)
                total += e["s"]
            files[key] = e
    out = dict(meta)
    out.update({"v": 1, "built": int(time.time()), "files": files})
    with open(os.path.join(dest, "bundle.json"), "w") as f:
        json.dump(out, f, separators=(",", ":"))
    return {"files": len(files), "bytes": total, "blobs": len(os.listdir(blobs))}


def _read_container(container, path):
    r = subprocess.run(["docker", "exec", container, "cat", path], capture_output=True, timeout=30)
    return r.stdout.decode("utf-8", "replace") if r.returncode == 0 else ""


def collect_bundle(dest, say=lambda m: None):
    """The bundle for the next build (copies the files out of Umbrel and the apps first)."""
    import shutil
    import tempfile
    dash = conf().get("DASH_DOMAIN", "")
    names = containers()
    tmp = tempfile.mkdtemp(prefix="harrbor-bundle-")
    try:
        if "umbrel" not in names:
            raise RuntimeError("Umbrel is not running")
        _docker_cp("umbrel", UMBREL_UI, os.path.join(tmp, "umbrel"))
        umbrel_index = _read_container("umbrel", UMBREL_UI + "/index.html.studio-orig")
        live_index = open(os.path.join(tmp, "umbrel", "index.html"), errors="replace").read() \
            if os.path.exists(os.path.join(tmp, "umbrel", "index.html")) else ""
        sources = [("dash", os.path.join(tmp, "umbrel"), "", exclude_umbrel, "index.html", False, None)] + _studio_sources(STUDIO_HOME)
        hosts, immich_v, foto = {}, "", {}
        for kind, pat, src, prefix, fb in APP_SHELLS:
            c = find_container(pat, names)
            if not c:
                say("built-in files: %s is not running, left out" % kind)
                continue
            d = os.path.join(tmp, kind)
            _docker_cp(c, src, d)
            hosts[kind] = kind
            sources.append((kind, d, prefix, exclude_app, fb, False, None))
            if kind == "immich" and os.path.exists(os.path.join(d, "_app", "version.json")):
                immich_v = open(os.path.join(d, "_app", "version.json")).read()
            if kind == "howlesh-foto-scale":
                foto = hash_tree_local(d)
        key = bundle_key(umbrel_index, immich_v, foto)
        if os.path.isdir(dest):
            shutil.rmtree(dest)
        info = collect_from(sources, dest, {"dash": dash, "studio_v": studio_v_of(live_index), "key": key, "hosts": hosts})
        info["key"] = key
        return info
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def live_files():
    """What the server has now, for the files whose names do not change (hashed where they are, nothing copied)."""
    names = containers()
    files, hosts, immich_v, foto, umbrel_index, live_index = {}, {}, "", {}, "", ""
    if "umbrel" in names:
        hashes = hash_tree_container("umbrel", UMBREL_UI)
        files.update(entries_for("dash", hashes, "", exclude_umbrel, "index.html"))
        umbrel_index = _read_container("umbrel", UMBREL_UI + "/index.html.studio-orig")
        live_index = _read_container("umbrel", UMBREL_UI + "/index.html")
    for kind, d, prefix, excl, fb, sv, rename in _studio_sources(STUDIO_HOME):
        files.update(entries_for(kind, hash_tree_local(d), prefix, excl, fb, sv, rename))
    for kind, pat, src, prefix, fb in APP_SHELLS:
        c = find_container(pat, names)
        if not c:
            continue
        hashes = hash_tree_container(c, src)
        hosts[kind] = kind
        files.update(entries_for(kind, hashes, prefix, exclude_app, fb))
        if kind == "immich":
            immich_v = _read_container(c, src + "/_app/version.json")
        if kind == "howlesh-foto-scale":
            foto = hashes
    return files, hosts, bundle_key(umbrel_index, immich_v, foto), studio_v_of(live_index)


def live_manifest_from(files, hosts, key, studio_v, dash):
    """Only the files a built-in copy may be out of date for (no sizes, no content)."""
    keep = {k: {"h": e["h"]} for k, e in files.items() if not e.get("i") and not e.get("fb")}
    return {"v": 1, "at": int(time.time()), "dash": dash, "studio_v": studio_v, "key": key, "hosts": hosts, "files": keep}


def write_live_manifest():
    files, hosts, key, sv = live_files()
    m = live_manifest_from(files, hosts, key, sv, conf().get("DASH_DOMAIN", ""))
    os.makedirs(STATE_DIR, exist_ok=True)
    tmp = BUNDLE_LIVE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(m, f, separators=(",", ":"))
    os.replace(tmp, BUNDLE_LIVE)
    return m


def cmd_bundle_manifest(args):
    m = write_live_manifest()
    print(json.dumps({"ok": True, "files": len(m["files"]), "key": m["key"]}))


# ------------------------------------------------------------------ commands
def cmd_state(args):
    ensure_cron()
    st = load(STATE, {})
    run = building()
    log = ""
    try:
        with open(LOG, errors="replace") as f:
            log = f.read()[-6000:]
    except OSError:
        pass
    st["running"] = run
    keys = os.path.exists(os.path.join(KEYS, "android.jks"))
    print(json.dumps({"state": st, "settings": settings(), "feed": load(FEED, {}), "log": log,
                      "android_key": keys, "kit": kit_version(), "image": image_present()}))


def cmd_settings(args):
    s = settings()
    try:
        new = json.loads(args[0]) if args else {}
    except ValueError:
        new = {}
    if "auto" in new:
        s["auto"] = bool(new["auto"])
    if "engine" in new and new["engine"] in ENGINES:      # kit 2.33: Studio > Apps > Engine (used by the next build)
        s["engine"] = new["engine"]
    if "storage_mb" in new:
        try:
            s["storage_mb"] = max(1000, min(200000, int(new["storage_mb"])))
        except (TypeError, ValueError):
            pass
    # kit 2.17: the apps' name, icon picture and the colour behind it (used by the next build)
    if "name" in new:
        n = str(new["name"] or "").strip()
        s["name"] = n if NAME_RE.match(n) else "Harrbor"
    if "icon" in new:
        ic = new["icon"] if isinstance(new["icon"], str) else ""
        pm = PRESET_RE.match(ic)
        s["icon"] = ic if MEDIA_RE.match(ic) or (pm and os.path.isfile(os.path.join(SRC, "icons", pm.group(1) + ".svg"))) else ""
    if "icon_bg" in new:
        s["icon_bg"] = new["icon_bg"] if isinstance(new["icon_bg"], str) and BG_RE.match(new["icon_bg"]) else ""
    if "media_dir" in new and isinstance(new["media_dir"], str) and os.path.isabs(new["media_dir"]):
        s["media_dir"] = new["media_dir"]
    save(SETTINGS, s)
    write_feed()
    print(json.dumps(s))


def image_present():
    try:
        return subprocess.run(["docker", "image", "inspect", IMAGE], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=20).returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def run_logged(cmd, logf):
    logf.write("$ %s\n" % " ".join(cmd))
    logf.flush()
    p = subprocess.run(cmd, stdout=logf, stderr=subprocess.STDOUT)
    return p.returncode


def prune_out(st):
    """Keep the current and the previous build of each app in work/out (about 200 MB each pair); older ones go."""
    keep = {(st.get(p) or {}).get("file") for p in ("windows", "android")}
    try:
        for pat in (r"^Harrbor-Setup-(\d+)\.exe$", r"^Harrbor-(\d+)\.apk$"):
            builds = sorted((int(m.group(1)), n) for n in os.listdir(OUT) for m in [re.match(pat, n)] if m)
            for _, n in builds[:-2]:
                if n not in keep:
                    os.remove(os.path.join(OUT, n))
    except OSError:
        pass


def cmd_build(args, reason="started from Studio"):
    what = (args[0] if args else "all").lower()
    plats = ["android", "windows"] if what == "all" else [what]
    if any(p not in ("android", "windows") for p in plats):
        print("usage: harrbor.py build android|windows|all")
        return 2
    os.makedirs(STATE_DIR, exist_ok=True)
    fd = os.open(LOCK, os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        print("a build is already running")
        return 1
    st = load(STATE, {})
    c, s = conf(), settings()
    eng = ENGINES.get(s["engine"], Gecko)
    st["running"] = {"what": what, "started": int(time.time()), "reason": reason}
    st.pop("last_error", None)
    save(STATE, st)
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(KEYS, mode=0o700, exist_ok=True)
    ok = True
    with open(LOG, "w") as logf:
        def say(m):
            logf.write("[%s] %s\n" % (time.strftime("%H:%M:%S"), m))
            logf.flush()
        try:
            say("Harrbor build (%s): %s, %s" % (reason, ", ".join(plats), time.strftime("%Y-%m-%d")))
            if not c.get("DASH_DOMAIN"):
                raise RuntimeError("no dashboard domain in %s (setup.sh settings)" % CONF)
            try:
                latest = eng.latest()
            except Exception as e:
                if not st.get("engine_version"):
                    raise RuntimeError("could not look up the newest engine (%s); try again in a few minutes" % e)
                latest = {"engine": st["engine_version"], "android": st.get("android_engine", "")}
                say("could not look up the newest engine (%s): building with the last one" % e)
            say("engine: %s" % eng.label(latest))
            dockerfile = os.path.join(SRC, "builder", "Dockerfile")
            dhash = hashlib.sha1(open(dockerfile, "rb").read()).hexdigest()[:12]
            if not image_present() or st.get("image_hash") != dhash:
                say("preparing the builder (first time: downloads about 1.5 GB, takes a few minutes)")
                if run_logged(["docker", "build", "-t", IMAGE, "--build-arg", "GRADLE_VERSION=" + GRADLE,
                               os.path.join(SRC, "builder")], logf):
                    raise RuntimeError("the builder could not be prepared (log above)")
                st["image_hash"] = dhash
            build = int(st.get("build", 0)) + 1
            version = "%s-%d" % (kit_version(), build)
            dash = c["DASH_DOMAIN"]
            hosts = ",".join(h for h in (dash, c.get("CLOUD_DOMAIN", ""), c.get("OFFICE_HOST", "")) if h)
            icon = os.path.join(WORK, "icon.svg")
            make_icon(s, icon)
            # kit 2.35: the dashboard's and the personal apps' files, built in
            use_bundle = "0"
            try:
                say("collecting the built-in files (dashboard, Studio, Immich, Foto Scale)")
                info = collect_bundle(os.path.join(WORK, "bundle"), say)
                mb = info["bytes"] / 1048576.0
                say("built-in files: %d (%d distinct, %.1f MB)" % (info["files"], info["blobs"], mb))
                if mb > 500:
                    say("WARNING: the built-in files are over 500 MB")
                st["bundle"] = {"files": info["files"], "bytes": info["bytes"], "built": int(time.time()), "key": info["key"]}
                use_bundle = "1"
                try:
                    write_live_manifest()
                except Exception as e:
                    say("could not write the live list of files: %s" % e)
            except Exception as e:
                say("built-in files skipped: %s" % e)
            env = {"HB_NAME": s.get("name") if NAME_RE.match(s.get("name") or "") else "Harrbor", "HB_VERSION": version, "HB_BUILD": str(build), "HB_DASH": "https://%s/" % dash, "HB_HOSTS": hosts,
                   "HB_FEED": "https://%s/studio/harrbor/feed.json" % dash, "HB_ENGINE_VERSION": latest["engine"],
                   "HB_GECKOVIEW": latest["android"], "HB_AGP": AGP, "HB_COMPILE_SDK": COMPILE_SDK, "HB_COMPILE_SDK_MINOR": COMPILE_SDK_MINOR,
                   "HB_TARGET_SDK": TARGET_SDK, "HB_CACHE_KB": str(max(262144, (s["storage_mb"] - 512) * 1024)),
                   "HB_ENGINE": s["engine"] if s["engine"] in ENGINES else "gecko", "HB_BUNDLE": use_bundle}
            for plat in plats:
                cmd = ["docker", "run", "--rm", "--name", "harrbor-build-" + plat, "--cpu-shares", "256", "--memory", "3500m",
                       "-v", "/etc/localtime:/etc/localtime:ro",      # the build log uses the server's clock
                       "-v", SRC + ":/src:ro", "-v", KEYS + ":/keys", "-v", WORK + ":/work", "-v", "harrbor-gradle:/root/.gradle"]
                for k, v in env.items():
                    cmd += ["-e", "%s=%s" % (k, v)]
                cmd += [IMAGE, "bash", "/src/build.sh", plat]
                say("building for %s (version %s)" % (plat, version))
                if run_logged(cmd, logf):
                    ok = False
                    say("the %s build failed (log above); the previous version stays available" % plat)
                    continue
                name = "Harrbor-%d.apk" % build if plat == "android" else "Harrbor-Setup-%d.exe" % build
                path = os.path.join(OUT, name)
                st[plat] = {"build": build, "version": version, "file": name, "sha256": sha256(path),
                            "size": os.path.getsize(path), "at": int(time.time())}
                # keep this build and the one before it
                pat = re.compile(r"^Harrbor-(Setup-)?(\d+)\.(apk|exe)$")
                mine = sorted((int(m.group(2)), f) for f in os.listdir(OUT) for m in [pat.match(f)]
                              if m and (m.group(3) == "apk") == (plat == "android"))
                for _, f in mine[:-2]:
                    os.remove(os.path.join(OUT, f))
            if any(st.get(p, {}).get("build") == build for p in plats):
                st["build"] = build
                st["engine_name"], st["engine_version"], st["android_engine"] = eng.name, latest["engine"], latest["android"]
                st["engine_key"] = s["engine"] if s["engine"] in ENGINES else "gecko"
                st["src_hash"] = src_hash()
                st["kit"] = kit_version()
                st["checked"] = int(time.time())
                for p in plats:
                    if st.get(p, {}).get("build") == build:
                        st[p]["engine"] = ("%s %s" % (eng.name, latest["engine"])) if p == "windows" else \
                            ("Chromium (Android System WebView)" if latest["android"] == "system" else "%s %s" % (eng.name, latest["android"]))
            if not ok:
                st["last_error"] = "a build failed: see the log"
        except Exception as e:
            ok = False
            st["last_error"] = str(e)
            say("stopped: %s" % e)
        finally:
            st["running"] = None
            st["finished"] = int(time.time())
            save(STATE, st)
            write_feed()
            prune_out(st)
            say("finished" + ("" if ok else " with problems"))
    os.close(fd)
    return 0 if ok else 1


def cmd_check(args):
    """Rebuild when there is something new: a Firefox release, or a kit that changed Harrbor's files."""
    ensure_cron()
    live = None
    try:
        live = write_live_manifest()       # kit 2.35: what the apps check their built-in files against
    except Exception as e:
        print("could not refresh the live list of files: %s" % e)
    s, st = settings(), load(STATE, {})
    if not s["auto"] or not st.get("build"):
        print("automatic rebuilds are off, or Harrbor was never built: nothing to do")
        return 0
    try:
        latest = ENGINES.get(s["engine"], Gecko).latest()
    except Exception as e:
        print("could not check the engine: %s" % e)
        return 1
    why = []
    if st.get("engine_key", "gecko") != s["engine"]:
        why.append("engine changed to %s" % ENGINE_LABELS.get(s["engine"], s["engine"]))
    elif latest["engine"] != st.get("engine_version"):
        why.append("new engine %s" % latest["engine"])
    if src_hash() != st.get("src_hash"):
        why.append("Harrbor itself changed (kit %s)" % kit_version())
    if live and st.get("bundle", {}).get("key") and live.get("key") != st["bundle"]["key"]:
        why.append("dashboard or app files changed")
    if not why:
        st["checked"] = int(time.time())
        save(STATE, st)
        print("up to date (engine %s)" % st.get("engine_version"))
        return 0
    plats = [p for p in ("android", "windows") if st.get(p)] or ["android", "windows"]
    return cmd_build(["all" if len(plats) == 2 else plats[0]], reason="automatic: " + ", ".join(why))


def main(argv):
    cmds = {"state": cmd_state, "build": cmd_build, "check": cmd_check, "settings": cmd_settings,
            "bundle-manifest": cmd_bundle_manifest}
    if not argv or argv[0] not in cmds:
        print(__doc__)
        return 2
    return cmds[argv[0]](argv[1:]) or 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
