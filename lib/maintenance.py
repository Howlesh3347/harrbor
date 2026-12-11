#!/usr/bin/env python3
"""Updates, saved versions and diagnostics for the server (used by Studio's Updates tab and by setup.sh).

    maintenance.py state                     everything the Updates tab shows, as JSON
    maintenance.py report [--text]           the server's state right now (versions, health)
    maintenance.py start <action> [arg]      start a job in the background; prints its id
        actions: check | ubuntu | reboot | umbrel | app <id> | kit <staged kit dir> | snapshot [label] | restore <id>
    maintenance.py job <id>                  a job's status, log, what changed, and the report to share
    maintenance.py keep <id> on|off          keep a saved version for good (never cleaned up)
    maintenance.py delete <id>               delete a saved version
    maintenance.py auto-check [--now]        check for updates if one is due (every 6 hours, after a restart or an
                                             update; cron asks every 15 minutes); no history entry
    maintenance.py run-job <id> <action> [arg]   (internal: the job itself)
    maintenance.py lock [--text]             (kit 2.29) running versions against the tested ones in versions.lock
    maintenance.py guard <app>               (kit 2.29) what the update guard shows before an app update

A "saved version" (snapshot) holds the setup layer, not the data: UmbrelOS's pinned version
(/opt/umbrel/docker-compose.yml), Umbrel Studio and the app router (code, settings, pictures), the Server Kit,
the server settings, and the services and repair jobs the kit installs. Going back restores those and, if the
UmbrelOS version differs, switches Umbrel back. It cannot undo Ubuntu package updates or app updates (apps
convert their data when they update): for those, a Contabo snapshot is the only complete undo.
Every job saves a version first, records the server's state before and after, and keeps what changed.
"""
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tarfile
import time
import urllib.error
import urllib.request

VERSION = "2.37.1"          # the kit's version: every part of the kit carries the same one (tools/set-version.py)
STATE = os.environ.get("SERVER_KIT_STATE", "/var/lib/server-kit")
SNAPS = os.path.join(STATE, "snapshots")
JOBS = os.path.join(STATE, "jobs")
STAGING = os.path.join(STATE, "staging")
UMBREL_DIR = os.environ.get("UMBREL_DIR", "/opt/umbrel")
UMBREL_DATA = os.path.join(UMBREL_DIR, "data")
STUDIO_HOME = os.environ.get("STUDIO_HOME_DIR", "/opt/umbrel-studio")
KIT_HOME = os.environ.get("SERVER_KIT_HOME", "/opt/server-kit")
CONF = os.environ.get("SERVER_KIT_CONF", "/etc/server-kit.conf")
SECRETS = os.environ.get("SERVER_KIT_SECRETS", "/root/.server-kit")
KEEP_AUTO = 6           # saved versions kept automatically (kept-for-good ones are extra)
KEEP_JOBS = 40
SNAP_PATHS = [          # the setup layer that a saved version holds
    os.path.join(UMBREL_DIR, "docker-compose.yml"), CONF, STUDIO_HOME, KIT_HOME,
    "/etc/systemd/system/umbrel-studio.service", "/etc/systemd/system/umbrel-app-router.service",
    "/etc/cron.d/umbrel-studio-watch", "/etc/cron.d/auto-sync-watch", "/etc/cron.d/copy-unlock-watch",
    "/etc/systemd/system/server-kit-cf-firewall.service",
    "/etc/server-kit", "/etc/cron.d/server-kit-jobs",          # kit 2.15: the one timer and its jobs
]
DASHBOARD_URL = os.environ.get("SERVER_KIT_DASHBOARD_URL", "http://127.0.0.1:80/")
UMBRELD = "UMBREL_DATA_DIR=/opt/umbrel/data node /opt/umbreld/node_modules/.bin/tsx /opt/umbreld/source/cli.ts"
DOCKER_PKGS = {"docker-ce", "docker-ce-cli", "containerd.io", "docker-compose-plugin", "docker-buildx-plugin", "docker-ce-rootless-extras"}
TITLES = {"check": "Check for updates", "ubuntu": "Update Ubuntu", "reboot": "Restart the server", "umbrel": "Update UmbrelOS",
          "app": "Update app", "kit": "Install a kit file", "snapshot": "Save a version", "restore": "Go back to a saved version"}


# ------------------------------------------------------------------------------------------ small helpers
def run(cmd, timeout=60, shell=False, env=None):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, shell=shell, env=env)
        return p.returncode, (p.stdout or "").strip(), (p.stderr or "").strip()
    except Exception as e:
        return 1, "", str(e)


def out(cmd, timeout=60):
    return run(cmd, timeout)[1]


def now():   # UTC with a Z, so the browser shows it in the viewer's own time
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def new_id(prefix=""):
    return prefix + time.strftime("%Y%m%d-%H%M%S")


def read_json(path, default=None):
    try:
        with open(path) as f:
            return json.load(f)
    except Exception:
        return default


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=1)
    os.replace(tmp, path)


def conf():
    c = {"NC_PORT": "8081", "OO_PORT": "5672", "STUDIO_PORT": "8790", "ROUTER_PORT": "8791", "DASH_DOMAIN": ""}
    try:
        for line in open(CONF):
            m = re.match(r'^\s*([A-Z_]+)=("?)([^"#]*)\2', line)
            if m:
                c[m.group(1)] = m.group(3).strip()
    except OSError:
        pass
    return c


def file_version(path, pattern=r'VERSION\s*=\s*"([^"]+)"'):
    try:
        m = re.search(pattern, open(path, encoding="utf-8", errors="replace").read(200000))
        return m.group(1) if m else ""
    except OSError:
        return ""


def http_status(url, timeout=6):
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "server-kit-health"})
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status
    except urllib.error.HTTPError as e:
        return e.code
    except Exception:
        return 0


def uc(*args, timeout=120):
    """Umbrel's own command line inside the umbrel container; returns parsed JSON or None."""
    q = " ".join("'" + a.replace("'", "'\\''") + "'" for a in args)
    code, so, se = run(["docker", "exec", "umbrel", "sh", "-c", UMBRELD + " client " + q], timeout=timeout)
    m = re.search(r"(\[|\{|true|false|null|\"|-?\d)", so or "")
    if not m:
        return None
    try:
        return json.loads(so[m.start():])
    except Exception:
        return None


def compose_image():
    try:
        m = re.search(r"^\s*image:\s*(\S+)", open(os.path.join(UMBREL_DIR, "docker-compose.yml")).read(), re.M)
        return m.group(1) if m else ""
    except OSError:
        return ""


def running_digest():
    img = out(["docker", "inspect", "-f", "{{.Image}}", "umbrel"])
    if not img:
        return ""
    ds = out(["docker", "image", "inspect", "-f", "{{range .RepoDigests}}{{println .}}{{end}}", img])
    return next((d for d in ds.split() if d.startswith("dockurr/umbrel@sha256:")), "")


def short(digest):
    return digest.split("sha256:")[-1][:12] if digest else ""


# ------------------------------------------------------------------------------------------ the state report
def report():
    """Everything worth comparing before and after an update."""
    c = conf()
    r = {"made": now(), "host": socket.gethostname()}
    try:
        osr = dict(re.findall(r'^(\w+)="?([^"\n]*)"?', open("/etc/os-release").read(), re.M))
        r["ubuntu"] = osr.get("PRETTY_NAME", "")
    except OSError:
        r["ubuntu"] = ""
    r["kernel"] = out(["uname", "-r"])
    r["reboot_needed"] = os.path.exists("/var/run/reboot-required")
    try:
        r["reboot_pkgs"] = open("/var/run/reboot-required.pkgs").read().split()
    except OSError:
        r["reboot_pkgs"] = []
    try:
        btime = int(re.search(r"^btime (\d+)", open("/proc/stat").read(), re.M).group(1))
        r["booted"] = time.strftime("%Y-%m-%d %H:%M", time.localtime(btime))
    except Exception:
        r["booted"] = ""
    try:
        du = shutil.disk_usage("/")
        r["disk"] = {"used_gb": round(du.used / 1e9, 1), "free_gb": round(du.free / 1e9, 1), "total_gb": round(du.total / 1e9, 1)}
    except Exception:
        r["disk"] = {}
    try:
        mem = dict((k, int(v.split()[0])) for k, v in re.findall(r"^(\w+):\s+(.+)$", open("/proc/meminfo").read(), re.M))
        r["memory"] = {"total_gb": round(mem["MemTotal"] / 1e6, 1), "available_gb": round(mem["MemAvailable"] / 1e6, 1)}
    except Exception:
        r["memory"] = {}
    pk = out(["dpkg-query", "-W", "-f", "${Package} ${Version}\n"], 60)
    r["packages"] = dict(l.split(" ", 1) for l in pk.splitlines() if " " in l)
    r["docker"] = out(["docker", "version", "--format", "{{.Server.Version}}"])
    r["umbrel"] = {"pinned": compose_image(), "running": running_digest(),
                   "version": (re.search(r'"version"\s*:\s*"([^"]+)"', out(["docker", "exec", "umbrel", "sh", "-c", "grep -m1 '\"version\"' /opt/umbreld/package.json"])) or [None, ""])[1]}
    apps = {}
    try:
        for n in sorted(os.listdir(os.path.join(UMBREL_DATA, "app-data"))):
            m = re.search(r'^version:\s*"?([^"\n]+)"?', open(os.path.join(UMBREL_DATA, "app-data", n, "umbrel-app.yml")).read(), re.M) \
                if os.path.exists(os.path.join(UMBREL_DATA, "app-data", n, "umbrel-app.yml")) else None
            apps[n] = m.group(1).strip() if m else ""
    except OSError:
        pass
    r["apps"] = apps
    cont = {}
    for line in out(["docker", "ps", "-a", "--format", "{{.Names}}\t{{.Image}}\t{{.Status}}"]).splitlines():
        p = line.split("\t")
        if len(p) == 3:
            st = "up" if p[2].startswith("Up") else ("restarting" if "Restarting" in p[2] else "stopped")
            cont[p[0]] = {"image": p[1], "state": st, "status": p[2]}
    r["containers"] = cont
    r["studio"] = {"studio": file_version(os.path.join(STUDIO_HOME, "static", "studio.js")),
                   "server": file_version(os.path.join(STUDIO_HOME, "server.py")),
                   "router": file_version(os.path.join(STUDIO_HOME, "app_router.py")),
                   "kit": file_version(os.path.join(KIT_HOME, "setup.sh"), r'KIT_VERSION="([^"]+)"')}
    svc = {}
    for s in ("umbrel-studio", "umbrel-app-router", "docker", "cron"):
        svc[s] = out(["systemctl", "is-active", s]) or "unknown"
    r["services"] = svc
    h = {"dashboard": http_status(DASHBOARD_URL),
         "studio": http_status("http://127.0.0.1:%s/studio/api/health" % c["STUDIO_PORT"]),
         "app router": http_status("http://127.0.0.1:%s/__studio_router_health" % c["ROUTER_PORT"])}
    if "nextcloud" in apps:
        h["nextcloud"] = http_status("http://127.0.0.1:%s/status.php" % c["NC_PORT"])
    if any(a.startswith("onlyoffice") for a in apps):
        h["onlyoffice"] = http_status("http://127.0.0.1:%s/healthcheck" % c["OO_PORT"])
    conn = next((n for n in cont if re.search(r"cloudflared.*connector", n)), "")
    tun = False
    if conn and cont[conn]["state"] == "up":
        logs = run(["docker", "logs", "--tail", "3000", conn], 30)
        tun = "Registered tunnel connection" in (logs[1] + logs[2])
    r["health"] = {k: ("ok" if 200 <= v < 400 else ("down" if v == 0 else "HTTP %d" % v)) for k, v in h.items()}
    r["health"]["tunnel"] = "ok" if tun else "not connected"
    return r


def diff(a, b):
    """What changed between two reports, as a list of {area, item, before, after}."""
    ch = []
    def add(area, item, x, y):
        if x != y:
            ch.append({"area": area, "item": item, "before": x, "after": y})
    add("system", "Ubuntu", a.get("ubuntu"), b.get("ubuntu"))
    add("system", "kernel", a.get("kernel"), b.get("kernel"))
    add("system", "restart needed", a.get("reboot_needed"), b.get("reboot_needed"))
    add("system", "Docker", a.get("docker"), b.get("docker"))
    pa, pb = a.get("packages", {}), b.get("packages", {})
    for p in sorted(set(pa) | set(pb)):
        add("packages", p, pa.get(p), pb.get(p))
    ua, ub = a.get("umbrel", {}), b.get("umbrel", {})
    add("umbrel", "UmbrelOS version", ua.get("version"), ub.get("version"))
    add("umbrel", "UmbrelOS image", short(ua.get("running")), short(ub.get("running")))
    add("umbrel", "pinned image", short(ua.get("pinned")) or ua.get("pinned"), short(ub.get("pinned")) or ub.get("pinned"))
    aa, ab = a.get("apps", {}), b.get("apps", {})
    for n in sorted(set(aa) | set(ab)):
        add("apps", n, aa.get(n), ab.get(n))
    ca, cb = a.get("containers", {}), b.get("containers", {})
    for n in sorted(set(ca) | set(cb)):
        x, y = ca.get(n) or {}, cb.get(n) or {}
        add("containers", n + " image", x.get("image"), y.get("image"))
        add("containers", n + " state", x.get("state"), y.get("state"))
    for k in sorted(set(a.get("studio", {})) | set(b.get("studio", {}))):
        add("studio", k, a.get("studio", {}).get(k), b.get("studio", {}).get(k))
    for k in sorted(set(a.get("services", {})) | set(b.get("services", {}))):
        add("services", k, a.get("services", {}).get(k), b.get("services", {}).get(k))
    for k in sorted(set(a.get("health", {})) | set(b.get("health", {}))):
        add("health", k, a.get("health", {}).get(k), b.get("health", {}).get(k))
    return ch


def diff_text(ch):
    if not ch:
        return "Nothing changed."
    lines = []
    pk = [c for c in ch if c["area"] == "packages"]
    for area, title in (("health", "Health"), ("umbrel", "UmbrelOS"), ("apps", "Apps"), ("studio", "Studio and the kit"),
                        ("system", "System"), ("services", "Services"), ("containers", "Containers")):
        cs = [c for c in ch if c["area"] == area]
        if cs:
            lines.append(title + ":")
            for c in cs:
                lines.append("  %s: %s -> %s" % (c["item"], "(none)" if c["before"] in (None, "") else c["before"],
                                                 "(none)" if c["after"] in (None, "") else c["after"]))
    if pk:
        up = [c for c in pk if c["before"] and c["after"]]
        new = [c for c in pk if not c["before"]]
        gone = [c for c in pk if not c["after"]]
        lines.append("Ubuntu packages: %d updated, %d new, %d removed" % (len(up), len(new), len(gone)))
        for c in pk[:200]:
            lines.append("  %s: %s -> %s" % (c["item"], c["before"] or "(new)", c["after"] or "(removed)"))
        if len(pk) > 200:
            lines.append("  ... and %d more" % (len(pk) - 200))
    return "\n".join(lines)


def report_summary(r):
    h = ", ".join("%s %s" % (k, v) for k, v in r.get("health", {}).items())
    u = r.get("umbrel", {})
    return "\n".join([
        "Server %s, %s, kernel %s, up since %s%s" % (r.get("host"), r.get("ubuntu"), r.get("kernel"), r.get("booted"),
                                                       ", RESTART NEEDED" if r.get("reboot_needed") else ""),
        "Disk %s GB free of %s; memory %s GB free of %s; Docker %s" % (r.get("disk", {}).get("free_gb"), r.get("disk", {}).get("total_gb"),
                                                                        r.get("memory", {}).get("available_gb"), r.get("memory", {}).get("total_gb"), r.get("docker")),
        "UmbrelOS %s (running %s, pinned %s)" % (u.get("version"), short(u.get("running")), short(u.get("pinned")) or u.get("pinned")),
        "Apps: " + ", ".join("%s %s" % (k, v) for k, v in r.get("apps", {}).items()),
        "Studio %s, server %s, router %s, kit %s" % tuple(r.get("studio", {}).get(k, "") for k in ("studio", "server", "router", "kit")),
        "Services: " + ", ".join("%s %s" % (k, v) for k, v in r.get("services", {}).items()),
        "Health: " + h,
        "Containers not up: " + (", ".join("%s (%s)" % (n, c["status"]) for n, c in r.get("containers", {}).items() if c["state"] != "up") or "none"),
    ])


# ------------------------------------------------------------------------------------------ saved versions
def snapshot(label="", reason="", keep=False):
    os.makedirs(SNAPS, mode=0o700, exist_ok=True)
    os.chmod(STATE, 0o700)
    sid = new_id()
    while os.path.exists(os.path.join(SNAPS, sid)):
        time.sleep(1); sid = new_id()
    d = os.path.join(SNAPS, sid)
    os.makedirs(d, mode=0o700)
    def skip(ti):
        n = ti.name
        if "/__pycache__" in n or n.endswith(".pyc") or "/data-before-restore-" in n or n.endswith("/data/backups") or "/data/backups/" in n:
            return None
        return ti
    with tarfile.open(os.path.join(d, "files.tar.gz"), "w:gz") as t:
        for p in SNAP_PATHS:
            if os.path.exists(p):
                t.add(p, arcname=p.lstrip("/"), filter=skip)
    r = report()
    write_json(os.path.join(d, "report.json"), r)
    meta = {"id": sid, "made": now(), "label": label or "Saved version", "reason": reason, "keep": bool(keep),
            "umbrel_version": r["umbrel"].get("version"), "umbrel_image": r["umbrel"].get("pinned"),
            "studio": r["studio"].get("studio"), "kit": r["studio"].get("kit"),
            "apps": r.get("apps", {}), "bytes": os.path.getsize(os.path.join(d, "files.tar.gz"))}
    write_json(os.path.join(d, "meta.json"), meta)
    prune_snapshots()
    return meta


def kit_notes(kit):
    """{version: short description} from a kit's CHANGELOG.md headings: '## 2.5.0 — 2026-11-27 — what it does'."""
    notes = {}
    try:
        for line in open(os.path.join(kit, "CHANGELOG.md"), encoding="utf-8"):
            m = re.match(r"^##\s+([0-9][\w.]*)\s+—\s+[0-9-]+\s+—\s+(.+?)\s*$", line)
            if m:
                notes[m.group(1)] = m.group(2)[:120]
    except OSError:
        pass
    return notes


def kit_short(v):
    return (v or "").split(" ")[0]


def drop_done_apps(chk):
    """App updates from the last check that are already installed (updated in Umbrel's App Store since) are left out,
    so Updates and the notice stop offering them before the next check (2.18.17)."""
    try:
        a = (chk or {}).get("apps") or {}
        if a.get("updates"):
            live = report_apps()
            a["updates"] = [x for x in a["updates"] if not (isinstance(x, dict) and x.get("version")
                            and live.get(x.get("id") or x.get("name") or "") == x.get("version"))]
            if a.get("installed") is not None:
                a["installed"].update(live)
    except Exception:
        pass
    return chk


def live_versions():
    """What is installed right now (cheap: reads version lines from files)."""
    v = {"studio": file_version(os.path.join(STUDIO_HOME, "static", "studio.js")),
         "server": file_version(os.path.join(STUDIO_HOME, "server.py")),
         "router": file_version(os.path.join(STUDIO_HOME, "app_router.py")),
         "kit": file_version(os.path.join(KIT_HOME, "setup.sh"), r'KIT_VERSION="([^"]+)"')}
    parts = {"offline copy (sw.js)": (os.path.join(STUDIO_HOME, "static", "sw.js"), None),
             "AI console": (os.path.join(STUDIO_HOME, "ai_console.py"), None),
             "Supercharge": (os.path.join(STUDIO_HOME, "supercharge.py"), None),
             "update tool": (os.path.join(KIT_HOME, "lib", "maintenance.py"), r'(?m)^VERSION = "([^"]+)"'),
             "Harrbor builder": (os.path.join(KIT_HOME, "lib", "harrbor.py"), r'(?m)^VERSION = "([^"]+)"'),
             "Cloudflare tool": (os.path.join(KIT_HOME, "lib", "cloudflare.py"), r'(?m)^VERSION = "([^"]+)"'),
             "edge Worker": (os.path.join(KIT_HOME, "lib", "edge-worker.js"), r'const VERSION = "([^"]+)"'),
             "job timer": (os.path.join(KIT_HOME, "lib", "jobs.py"), r'(?m)^VERSION = "([^"]+)"')}
    v["parts"] = {k: (file_version(p, pat) if pat else file_version(p)) or "older" for k, (p, pat) in parts.items() if os.path.exists(p)}
    v["kit_note"] = kit_notes(KIT_HOME).get(kit_short(v["kit"]), "")
    return v


def kit_job_label(j, notes):
    """'Install kit 2.5.0' and its description, also for jobs from before kits carried descriptions."""
    if j.get("action") != "kit":
        return j.get("title"), j.get("note", "")
    ver = j.get("kit_version", "")
    if not ver:   # older jobs: the version is in their log
        try:
            m = re.search(r"from the uploaded file \(version ([^ )]+)", open(os.path.join(JOBS, j["id"], "log.txt"), encoding="utf-8").read())
            ver = m.group(1) if m else ""
        except OSError:
            pass
    return ("Install kit " + ver) if ver else j.get("title"), j.get("note") or notes.get(ver, "")


def snapshots():
    out_ = []
    if os.path.isdir(SNAPS):
        for s in sorted(os.listdir(SNAPS), reverse=True):
            m = read_json(os.path.join(SNAPS, s, "meta.json"))
            if m:
                out_.append(m)
    return out_


def prune_snapshots():
    auto = [s for s in snapshots() if not s.get("keep")]
    for s in auto[KEEP_AUTO:]:
        shutil.rmtree(os.path.join(SNAPS, s["id"]), ignore_errors=True)


def set_keep(sid, on):
    p = os.path.join(SNAPS, os.path.basename(sid), "meta.json")
    m = read_json(p)
    if not m:
        raise SystemExit("no such saved version")
    m["keep"] = bool(on)
    write_json(p, m)
    return m


def delete_snapshot(sid):
    d = os.path.join(SNAPS, os.path.basename(sid))
    if not os.path.isdir(d):
        raise SystemExit("no such saved version")
    shutil.rmtree(d)


def restore(sid, log):
    d = os.path.join(SNAPS, os.path.basename(sid))
    meta = read_json(os.path.join(d, "meta.json"))
    if not meta:
        raise RuntimeError("no such saved version: " + sid)
    log("Going back to the version saved %s (%s)" % (meta["made"], meta["label"]))
    old_image = compose_image()
    with tarfile.open(os.path.join(d, "files.tar.gz")) as t:
        members = [m for m in t.getmembers() if not m.name.startswith("/") and ".." not in m.name.split("/")]
        # code folders are replaced as a whole (no newer files left behind); Studio's data is merged
        for top in (KIT_HOME, STUDIO_HOME + "/static"):
            rel = top.lstrip("/")
            if any(m.name == rel or m.name.startswith(rel + "/") for m in members) and os.path.isdir(top):
                shutil.rmtree(top)
        for m in members:
            target = "/" + m.name
            if m.isdir():
                os.makedirs(target, exist_ok=True)
                continue
            if not (m.isfile() or m.issym()):
                continue
            os.makedirs(os.path.dirname(target), exist_ok=True)
            if hasattr(tarfile, "tar_filter"):
                t.extract(m, "/", filter="tar")
            else:
                t.extract(m, "/")
        log("  restored %d files" % len([m for m in members if m.isfile()]))
        # a version saved before kit 2.15 brings back some of its own cron files: those jobs leave the one timer,
        # or they would run twice (the timer keeps the others)
        if not any(m.name.startswith("etc/server-kit/") for m in members):
            for cron, job in (("umbrel-studio-watch", "studio-repair"), ("copy-unlock-watch", "copy-unlock-repair"),
                              ("auto-sync-watch", "auto-sync-repair")):
                jf = "/etc/server-kit/jobs.d/" + job
                if os.path.exists("/etc/cron.d/" + cron) and os.path.exists(jf):
                    os.remove(jf)
                    log("  %s runs from its own cron file again (as in that saved version)" % job)
    run(["systemctl", "daemon-reload"])
    for s in ("umbrel-studio", "umbrel-app-router"):
        code = run(["systemctl", "restart", s])[0]
        log("  restarted %s%s" % (s, "" if code == 0 else " (failed)"))
    new_image = compose_image()
    if new_image and new_image != old_image:
        log("  UmbrelOS version differs: switching Umbrel back (2-3 minutes)")
        switch_umbrel(log)
    return meta


# ------------------------------------------------------------------------------------------ actions
def wait_web(log, secs=300):
    t = 0
    while t < secs:
        if http_status(DASHBOARD_URL, 5):
            return True
        time.sleep(5); t += 5
    log("  the dashboard did not answer within %d s" % secs)
    return False


def studio_repair(log):
    if os.path.exists(os.path.join(STUDIO_HOME, "install.sh")):
        code, so, se = run(["bash", os.path.join(STUDIO_HOME, "install.sh"), "repair"], 120)
        log("  Studio put back into the dashboard" if code == 0 else "  Studio repair said: " + (so + se)[-300:])


def switch_umbrel(log):
    code, so, se = run("cd '%s' && docker compose up -d" % UMBREL_DIR, 900, shell=True)
    log("  docker compose up -d: " + ("ok" if code == 0 else (so + se)[-400:]))
    if code != 0:
        raise RuntimeError("Umbrel did not start")
    log("  waiting for the dashboard...")
    wait_web(log)
    studio_repair(log)


def set_compose_image(img):
    p = os.path.join(UMBREL_DIR, "docker-compose.yml")
    s = open(p).read()
    shutil.copy2(p, p + ".before-" + time.strftime("%Y%m%d-%H%M%S"))
    s = re.sub(r"^(\s*image:\s*)\S+", lambda m: m.group(1) + img, s, count=1, flags=re.M)
    with open(p + ".tmp", "w") as f:
        f.write(s)
    os.replace(p + ".tmp", p)


def latest_umbrel_digest():
    """dockurr/umbrel:latest's fingerprint from Docker Hub, without downloading the image."""
    if "SERVER_KIT_FAKE_LATEST" in os.environ:   # tests
        return os.environ["SERVER_KIT_FAKE_LATEST"]
    try:
        tok = json.loads(urllib.request.urlopen(
            "https://auth.docker.io/token?service=registry.docker.io&scope=repository:dockurr/umbrel:pull", timeout=15).read())["token"]
        req = urllib.request.Request("https://registry-1.docker.io/v2/dockurr/umbrel/manifests/latest", method="HEAD", headers={
            "Authorization": "Bearer " + tok,
            "Accept": ", ".join(["application/vnd.oci.image.index.v1+json", "application/vnd.docker.distribution.manifest.list.v2+json",
                                 "application/vnd.oci.image.manifest.v1+json", "application/vnd.docker.distribution.manifest.v2+json"])})
        with urllib.request.urlopen(req, timeout=15) as r:
            d = r.headers.get("Docker-Content-Digest", "")
            return "dockurr/umbrel@" + d if d.startswith("sha256:") else ""
    except Exception:
        return ""


APT_LOCKS = ["/var/lib/dpkg/lock-frontend", "/var/lib/dpkg/lock", "/var/lib/apt/lists/lock", "/var/cache/apt/archives/lock"]


def apt_busy():
    """Is Ubuntu installing something right now? Asks who holds the package locks. (Not by process name:
    Ubuntu 24.04 always runs unattended-upgrade-shutdown, whose short name looks like a running update.)"""
    if shutil.which("fuser"):
        return run(["fuser"] + APT_LOCKS, 20)[0] == 0
    return run(["pgrep", "-x", "apt|apt-get|dpkg"])[0] == 0


def apt_wait(log):
    for i in range(90):
        if not apt_busy():
            return True
        if i == 0:
            log("  Ubuntu is busy with its own updates; waiting...")
        time.sleep(10)
    raise RuntimeError("apt stayed busy for 15 minutes")


APT_ENV = dict(os.environ, DEBIAN_FRONTEND="noninteractive", NEEDRESTART_MODE="a")
APT_OPTS = ["-y", "-o", "Dpkg::Options::=--force-confdef", "-o", "Dpkg::Options::=--force-confold"]


def ubuntu_state():
    """What an Ubuntu update would install now (kit 2.18.1). apt list --upgradable also lists packages that
    apt-get upgrade holds back on purpose (Ubuntu's phased, gradual rollout, or ones needing a removal), so those
    are counted apart and do not show as waiting: pressing Update could not install them anyway."""
    pend = []
    for line in out(["apt", "list", "--upgradable"], 120).splitlines():
        m = re.match(r"^([^/]+)/(\S+)\s+(\S+)\s+\S+\s+\[upgradable from: ([^\]]+)\]", line)
        if m:
            pend.append({"name": m.group(1), "suite": m.group(2), "to": m.group(3), "from": m.group(4)})
    code, sim, _ = run(["apt-get", "-s", "--with-new-pkgs", "upgrade"], 120, env=APT_ENV)
    held, phased = [], []
    if code == 0 and pend:
        will = set(re.findall(r"^Inst (\S+)", sim, re.M))
        m = re.search(r"deferred due to phasing:\n((?:\s+.*\n?)+)", sim)
        phased = m.group(1).split() if m else []
        held = [p["name"] for p in pend if p["name"] not in will and p["name"] in phased]
        kept = [p for p in pend if p["name"] not in will and p["name"] not in phased]
        pend = [p for p in pend if p["name"] in will] + kept    # kept back: Update installs those on their own (do_ubuntu)
    return {"pending": pend, "count": len(pend), "security": len([p for p in pend if "security" in p["suite"]]),
            "docker": sorted(p["name"] for p in pend if p["name"] in DOCKER_PKGS), "held": held,
            "reboot_needed": os.path.exists("/var/run/reboot-required")}


def do_check(log):
    res = {"checked": now()}
    log("Ubuntu: looking for updates...")
    apt_wait(log)
    code, so, se = run(["apt-get", "update", "-qq"], 600, env=APT_ENV)
    if code != 0:
        log("  apt-get update said: " + (se or so)[-300:])
    res["ubuntu"] = ubuntu_state()
    held = res["ubuntu"]["held"]
    log("  %d update(s) waiting%s%s" % (res["ubuntu"]["count"], (", including Docker" if res["ubuntu"]["docker"] else ""),
                                        ("; %d held back by Ubuntu's gradual rollout" % len(held) if held else "")))
    log("UmbrelOS: asking Docker Hub for the newest version...")
    cur, latest = running_digest(), latest_umbrel_digest()
    res["umbrel"] = {"running": cur, "pinned": compose_image(), "latest": latest, "version": report_umbrel_version(),
                     "update": bool(latest and cur and latest != cur), "known": bool(latest)}
    log("  " + ("a newer UmbrelOS is available" if res["umbrel"]["update"] else ("up to date" if latest else "could not reach Docker Hub")))
    log("Umbrel apps: asking Umbrel for app updates...")
    ups = uc("apps.updates.query")
    res["apps"] = {"known": isinstance(ups, list), "updates": ups if isinstance(ups, list) else [],
                   "installed": report_apps()}
    log("  %s" % ("%d app update(s)" % len(res["apps"]["updates"]) if res["apps"]["known"] else "Umbrel's command line did not answer"))
    res["studio"] = {"studio": file_version(os.path.join(STUDIO_HOME, "static", "studio.js")),
                     "server": file_version(os.path.join(STUDIO_HOME, "server.py")),
                     "router": file_version(os.path.join(STUDIO_HOME, "app_router.py")),
                     "kit": file_version(os.path.join(KIT_HOME, "setup.sh"), r'KIT_VERSION="([^"]+)"')}
    write_json(os.path.join(STATE, "last-check.json"), res)
    return res


CHECK_CRON = os.environ.get("SERVER_KIT_CHECK_CRON", "/etc/cron.d/server-kit-check")
CHECK_EVERY = 6 * 3600       # an automatic check every 6 hours
AUTO_LOCK = os.path.join(STATE, "auto-check.lock")


def add_job(name, every, cmd, note, old_cron, boot=False):
    """Hand a background job to the kit's one timer (lib/jobs.py, kit 2.15). False if that tool is missing."""
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import jobs
        jobs.add(name, every, cmd, note, old_cron, boot)
        return True
    except Exception:
        return False
    finally:
        sys.path.pop(0)


def ensure_check_cron():
    """The automatic update check: asked every 15 minutes (and after a restart), auto_check() decides whether one is
    due (cheap)."""
    me = os.path.join(KIT_HOME, "lib", "maintenance.py")
    if not os.path.isfile(me):
        me = os.path.abspath(__file__)
    if add_job("update-check", 15, "python3 %s auto-check" % me, "check for updates (Studio > Updates)", CHECK_CRON, boot=True):
        return
    body = ("# Server Kit: check for updates by itself (Studio > Updates). Runs only when due: every 6 hours,\n"
            "# after a restart, and after an update.\n"
            "*/15 * * * * root python3 %s auto-check >/dev/null 2>&1\n"
            "@reboot root sleep 120; python3 %s auto-check >/dev/null 2>&1\n" % (me, me))
    try:
        if os.path.isdir(os.path.dirname(CHECK_CRON)) and (not os.path.exists(CHECK_CRON) or open(CHECK_CRON).read() != body):
            with open(CHECK_CRON, "w") as f:
                f.write(body)
            os.chmod(CHECK_CRON, 0o644)
    except OSError:
        pass


def tidy():
    """Small fixes that do not survive a restart on their own (run with every automatic check, every 15 minutes):
    Immich's machine-learning container is started again by Umbrel after a restart or app update even though the
    kit switched machine learning off (IMMICH_ML=off): stop it again, if Immich's own setting is still off."""
    if (conf().get("IMMICH_ML") or "off") != "off":
        return
    run = lambda cmd: subprocess.run(cmd, capture_output=True, text=True, timeout=30)
    try:
        if run(["docker", "inspect", "-f", "{{.State.Running}}", "immich_machine-learning_1"]).stdout.strip() != "true":
            return
        q = run(["docker", "exec", "immich_postgres_1", "psql", "-U", "immich", "-d", "immich", "-qAt", "-c",
                 "select value->'machineLearning'->>'enabled' from system_metadata where key='system-config'"]).stdout.strip()
        if q == "false":
            run(["docker", "stop", "immich_machine-learning_1"])
            with open(os.path.join(STATE, "tidy.log"), "a") as f:
                f.write(time.strftime("%Y-%m-%d %H:%M ") + "stopped immich_machine-learning_1 (IMMICH_ML=off)\n")
    except (OSError, subprocess.SubprocessError):
        pass


def auto_check(force=False):
    """Check for updates without a history entry, when due: the last check is 6 hours old, came before the last update
    (stale) or before the server last started. Never while an update job runs."""
    import fcntl
    tidy()
    last = read_json(os.path.join(STATE, "last-check.json"), {}) or {}
    why = "asked" if force else ""
    if not why:
        try:
            import calendar
            t = calendar.timegm(time.strptime(last.get("checked", ""), "%Y-%m-%dT%H:%M:%SZ"))
        except (ValueError, TypeError, OverflowError):
            t = 0
        booted = time.time() - float(open("/proc/uptime").read().split()[0]) if os.path.exists("/proc/uptime") else 0
        if not t:
            why = "never checked"
        elif last.get("stale"):
            why = "after an update"
        elif booted and t < booted - 60:
            why = "after a restart"
        elif time.time() - t > CHECK_EVERY:
            why = "every 6 hours"
    if not why:
        return None
    os.makedirs(STATE, exist_ok=True)
    with open(AUTO_LOCK, "a") as lf:
        try:
            fcntl.flock(lf, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return None                      # one is already checking
        for _ in range(40):                  # an update job is running: wait for it (up to 20 minutes), then check
            if not current_job():
                break
            time.sleep(30)
        else:
            return None
        with open(os.path.join(STATE, "auto-check.log"), "w", buffering=1) as logf:
            def log(m):
                logf.write(time.strftime("%H:%M:%S UTC ", time.gmtime()) + m + "\n")
            log("Automatic check (%s)" % why)
            res = do_check(log)
            res["auto"] = why
            write_json(os.path.join(STATE, "last-check.json"), res)
            return res


def auto_check_running():
    import fcntl
    try:
        with open(AUTO_LOCK, "a") as lf:
            fcntl.flock(lf, fcntl.LOCK_EX | fcntl.LOCK_NB)
            fcntl.flock(lf, fcntl.LOCK_UN)
        return False
    except OSError:
        return True


def report_umbrel_version():
    m = re.search(r'"version"\s*:\s*"([^"]+)"', out(["docker", "exec", "umbrel", "sh", "-c", "grep -m1 '\"version\"' /opt/umbreld/package.json"]))
    return m.group(1) if m else ""


def report_apps():
    try:
        return {n: (re.search(r'^version:\s*"?([^"\n]+)"?', open(os.path.join(UMBREL_DATA, "app-data", n, "umbrel-app.yml")).read(), re.M) or [None, ""])[1]
                for n in sorted(os.listdir(os.path.join(UMBREL_DATA, "app-data")))}
    except OSError:
        return {}


def do_ubuntu(log):
    apt_wait(log)
    for args, label in ((["apt-get", "update", "-qq"], "update"), (["apt-get"] + APT_OPTS + ["--with-new-pkgs", "upgrade"], "upgrade")):
        log("apt-get %s ..." % label)
        p = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=APT_ENV)
        for line in p.stdout:
            line = line.rstrip()
            if line and not line.startswith(("Reading database", "(Reading database")):
                log("  " + line[:300])
        if p.wait() != 0:
            raise RuntimeError("apt-get %s failed" % label)
    # kit 2.18.1: packages "kept back" (they need a new package) are installed on their own, as long as nothing
    # would have to be removed for them; Ubuntu's phased ones wait for Ubuntu
    st = ubuntu_state()
    kept = [p["name"] for p in st["pending"]]
    if kept:
        code, sim, _ = run(["apt-get", "-s", "install", "--only-upgrade"] + kept, 120, env=APT_ENV)
        if code == 0 and not re.search(r"^Remv ", sim, re.M):
            log("apt-get install (kept back: %s) ..." % " ".join(kept))
            code, so, se = run(["apt-get"] + APT_OPTS + ["install", "--only-upgrade"] + kept, 1800, env=APT_ENV)
            for line in (so + "\n" + se).splitlines()[-15:]:
                if line.strip():
                    log("  " + line[:300])
        else:
            log("Not installed (would remove other packages): " + " ".join(kept))
    run(["apt-get", "-y", "autoremove", "--purge"], 600, env=APT_ENV)
    log("Checking that everything came back...")
    wait_web(log, 600)
    studio_repair(log)
    if os.path.exists("/var/run/reboot-required"):
        log("Ubuntu asks for a restart to finish (button: Restart the server).")
    # what is left, straight away, so Updates and the notice stop offering what was just installed
    try:
        st = ubuntu_state()
        lc = read_json(os.path.join(STATE, "last-check.json"), {}) or {}
        if lc:
            lc["ubuntu"] = st
            write_json(os.path.join(STATE, "last-check.json"), lc)
        log("Left: %d update(s)%s." % (st["count"], ("; %d held back by Ubuntu's gradual rollout (they install by themselves in a later update)" % len(st["held"]) if st["held"] else "")))
    except Exception as e:
        log("Could not recount: %s" % e)


def do_reboot(log):
    log("Restarting the server in 5 seconds. Everything starts again by itself (2-3 minutes).")
    if shutil.which("systemd-run") and run(["systemd-run", "--on-active=5", "--timer-property=AccuracySec=1s", "systemctl", "reboot"])[0] == 0:
        return
    subprocess.Popen(["sh", "-c", "sleep 5; systemctl reboot"], start_new_session=True)


def do_umbrel(log):
    cur = running_digest()
    latest = latest_umbrel_digest()
    if not latest:
        log("Docker Hub's quick check failed; downloading the newest UmbrelOS to compare...")
        run(["docker", "pull", "-q", "dockurr/umbrel:latest"], 1800)
        ds = out(["docker", "image", "inspect", "-f", "{{range .RepoDigests}}{{println .}}{{end}}", "dockurr/umbrel:latest"])
        latest = next((d for d in ds.split() if d.startswith("dockurr/umbrel@sha256:")), "")
    if not latest:
        raise RuntimeError("could not find out the newest UmbrelOS")
    if latest == cur:
        log("You already run the newest UmbrelOS (%s)." % short(cur))
        return
    log("Downloading UmbrelOS %s (about 400 MB)..." % short(latest))
    code, so, se = run(["docker", "pull", "-q", latest], 1800)
    if code != 0:
        raise RuntimeError("download failed: " + (se or so)[-300:])
    set_compose_image(latest)
    log("Pinned to %s; restarting Umbrel on it (2-3 minutes)..." % short(latest))
    switch_umbrel(log)
    lock = os.path.join(KIT_HOME, "versions.lock")
    if os.path.exists(lock):
        s = re.sub(r'^UMBREL_IMAGE=.*$', 'UMBREL_IMAGE="%s"' % latest, open(lock).read(), flags=re.M)
        s = re.sub(r'^UMBREL_VERSION=.*$', 'UMBREL_VERSION="%s"' % report_umbrel_version(), s, flags=re.M)
        open(lock, "w").write(s)
    log("UmbrelOS updated to %s." % (report_umbrel_version() or short(latest)))


# ------------------------------------------------------------------------------------------ version lock (kit 2.29)
LOCK_KEYS = ("LOCK_MADE", "UMBREL_VERSION", "UMBREL_IMAGE", "UMBREL_APPS", "APP_VERSIONS", "DOCKER_VERSION", "KIT_VERSION_MADE")


def lock_path():
    return os.path.join(KIT_HOME, "versions.lock")


def read_lock():
    """versions.lock as a dict (KEY="value" lines)."""
    d = {}
    try:
        for line in open(lock_path(), encoding="utf-8"):
            m = re.match(r'^([A-Z_]+)="?([^"\n]*)"?\s*$', line.strip())
            if m:
                d[m.group(1)] = m.group(2)
    except OSError:
        pass
    return d


def lock_apps(lock=None):
    lock = read_lock() if lock is None else lock
    return dict(x.split("=", 1) for x in (lock.get("APP_VERSIONS") or "").split() if "=" in x)


def lock_set(key, value):
    """Change (or add) one line of versions.lock, keeping the comments and order."""
    p = lock_path()
    try:
        s = open(p, encoding="utf-8").read()
    except OSError:
        return False
    line = '%s="%s"' % (key, value)
    s = re.sub(r"^%s=.*$" % key, line, s, flags=re.M) if re.search(r"^%s=" % key, s, re.M) else s.rstrip("\n") + "\n" + line + "\n"
    tmp = p + ".new"
    open(tmp, "w", encoding="utf-8").write(s)
    os.replace(tmp, p)
    return True


def lock_set_app(app, version):
    """A guarded update finished healthy: this app version counts as tested from now on."""
    apps = lock_apps()
    apps[app] = version
    return lock_set("APP_VERSIONS", " ".join("%s=%s" % (k, apps[k]) for k in sorted(apps)))


def docker_version():
    return out(["docker", "version", "--format", "{{.Server.Version}}"])


def lock_status():
    """Every locked part: running version, tested version, and tested / untested / not in the lock."""
    lock = read_lock()
    items = []
    def add(part, label, running, tested, same=None):
        if not tested:
            st = "unlisted"
        elif same if same is not None else (running == tested):
            st = "tested"
        else:
            st = "untested"
        items.append({"part": part, "label": label, "running": running or "", "tested": tested or "", "state": st})
    pinned = compose_image()
    run_d = running_digest()
    want = lock.get("UMBREL_IMAGE", "")
    add("umbrel", "UmbrelOS", report_umbrel_version() or short(run_d), lock.get("UMBREL_VERSION") or short(want),
        same=bool(want) and want.split("@")[-1] in (run_d or "") and pinned == want)
    tested_apps = lock_apps(lock)
    for app, ver in sorted(report_apps().items()):
        add("app:" + app, app, ver, tested_apps.get(app, ""))
    add("docker", "Docker", docker_version(), lock.get("DOCKER_VERSION", ""))
    return {"lock_made": lock.get("LOCK_MADE", ""), "has_lock": bool(lock), "items": items,
            "untested": [i["label"] for i in items if i["state"] == "untested"]}


def guard_info(app, fresh=False):
    """What the update dialog says: from -> to, and whether the new version was tested with this kit."""
    if not re.match(r"^[a-z0-9-]{1,60}$", app or ""):
        raise SystemExit("not an app id")
    cur = report_apps().get(app, "")
    # the last update check's list (every 6 hours and after each update): instant, where asking Umbrel takes ~6 s
    try:
        ups = json.load(open(os.path.join(STATE, "last-check.json"))).get("apps", {}).get("updates")
    except (OSError, ValueError, AttributeError):
        ups = None
    if fresh or not isinstance(ups, list):
        ups = uc("apps.updates.query")
    new = ""
    if isinstance(ups, list):
        for u in ups:
            if isinstance(u, dict) and (u.get("id") == app or u.get("appId") == app):
                new = str(u.get("version") or u.get("latestVersion") or "")
    tested = lock_apps().get(app, "")
    name = app
    try:
        m = re.search(r'^name:\s*"?([^"\n]+)"?', open(os.path.join(UMBREL_DATA, "app-data", app, "umbrel-app.yml")).read(), re.M)
        name = m.group(1).strip() if m else app
    except OSError:
        pass
    return {"app": app, "name": name, "from": cur, "to": new, "tested_version": tested,
            "to_tested": bool(new) and new == tested, "running_tested": bool(cur) and cur == tested}


def do_app(app, log):
    if not re.match(r"^[a-z0-9-]+$", app or ""):
        raise RuntimeError("not an app id")
    before = report_apps().get(app, "")
    log("Updating %s (from %s); Umbrel downloads the new version, then restarts the app..." % (app, before or "?"))
    res = uc("apps.update.mutate", "--appId", json.dumps(app), timeout=3600)
    log("  Umbrel answered: %s" % json.dumps(res))
    for _ in range(120):
        st = uc("apps.state.query", "--appId", json.dumps(app))
        state = st.get("state") if isinstance(st, dict) else st
        if state in ("ready", "running", "stopped"):
            break
        time.sleep(10)
    after = report_apps().get(app, "")
    log("%s: %s -> %s" % (app, before or "?", after or "?"))
    if res is False:
        raise RuntimeError("Umbrel refused the update (see Umbrel > App Store for the reason)")
    if after and state in ("ready", "running"):      # kit 2.29: healthy after the update, so this version is now tested
        if lock_set_app(app, after):
            log("  %s %s recorded as tested in versions.lock" % (app, after))


def do_kit(staged, log):
    kit = os.path.join(staged, "server-kit")
    if not os.path.isfile(os.path.join(kit, "setup.sh")):
        raise RuntimeError("that kit file has no setup.sh")
    log("Installing Studio and the kit from the uploaded file (version %s)..." % file_version(os.path.join(kit, "setup.sh"), r'KIT_VERSION="([^"]+)"'))
    for step in (["studio"], ["speed"] if os.path.exists(os.path.join(SECRETS, "cloudflare-api-token")) else []):
        if not step:
            continue
        p = subprocess.Popen(["bash", os.path.join(kit, "setup.sh"), "install"] + step, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, stdin=subprocess.DEVNULL)
        for line in p.stdout:
            log("  " + line.rstrip()[:300])
        if p.wait() != 0:
            raise RuntimeError("the %s step failed" % step[0])
    # kit 2.15: the kit's background jobs move from their own cron files to one timer (lib/jobs.py)
    code, so, se = run(["python3", os.path.join(kit, "lib", "jobs.py"), "migrate"], 60)
    if so.strip():
        log("  " + so.strip()[:300])
    # Studio's files are loaded with their version in the address (Studio 1.18.1+), so Cloudflare's saved copy of
    # an older version is simply not used: nothing to clear by hand. Devices show "Your dashboard was updated: Reload".
    log("Studio's files now load under a new address, so devices get the new version (they offer a Reload).")
    # if the kit was uploaded to /root/server-kit's place, keep that copy current too (plugins repair from there)
    if os.path.isdir("/root/server-kit") and os.path.isfile("/root/server-kit/setup.sh"):
        shutil.rmtree("/root/server-kit.previous", ignore_errors=True)
        shutil.move("/root/server-kit", "/root/server-kit.previous")
        shutil.copytree(kit, "/root/server-kit", symlinks=True)
        log("  /root/server-kit updated too (the old one is in /root/server-kit.previous)")
    shutil.rmtree(staged, ignore_errors=True)


# ------------------------------------------------------------------------------------------ jobs
def job_dir(jid):
    return os.path.join(JOBS, os.path.basename(jid))


def current_job():
    for j in jobs()[:3]:
        if j.get("state") in ("queued", "running"):
            # a job whose process died (server restart) is marked as interrupted
            pid = j.get("pid")
            alive = pid and os.path.exists("/proc/%d" % pid)
            if not alive and time.time() - j.get("t", 0) > 30:
                j["state"] = "interrupted"
                write_json(os.path.join(job_dir(j["id"]), "status.json"), j)
                continue
            return j
    return None


def jobs():
    out_ = []
    if os.path.isdir(JOBS):
        for j in sorted(os.listdir(JOBS), reverse=True):
            s = read_json(os.path.join(JOBS, j, "status.json"))
            if s:
                out_.append(s)
    return out_


def start(action, arg=""):
    if action not in TITLES:
        raise SystemExit("unknown action")
    cur = current_job()
    if cur:
        raise SystemExit("busy: %s is still running" % cur.get("title"))
    os.makedirs(JOBS, mode=0o700, exist_ok=True)
    jid = new_id("job-")
    while os.path.exists(job_dir(jid)):
        time.sleep(1); jid = new_id("job-")
    title = TITLES[action] + ((" " + arg) if action == "app" else "")
    extra = {}
    if action == "kit":    # the kit says what it is: its version and the short description from its changelog
        kit = os.path.join(arg, "server-kit")
        ver = kit_short(file_version(os.path.join(kit, "setup.sh"), r'KIT_VERSION="([^"]+)"'))
        if ver:
            title = "Install kit " + ver
            extra = {"kit_version": ver, "note": kit_notes(kit).get(ver, "")}
    write_json(os.path.join(job_dir(jid), "status.json"), dict({"id": jid, "action": action, "arg": arg, "title": title,
                                                                "state": "queued", "started": now(), "t": time.time()}, **extra))
    cmd = [sys.executable, os.path.abspath(__file__), "run-job", jid, action] + ([arg] if arg else [])
    if shutil.which("systemd-run") and not os.environ.get("SERVER_KIT_NO_SYSTEMD"):
        # its own unit: it keeps running when Studio's service restarts (as it does during a kit update)
        env = ["--setenv=%s=%s" % (k, os.environ[k]) for k in os.environ if k.startswith(("SERVER_KIT_", "UMBREL_DIR", "STUDIO_HOME_DIR"))]
        code, so, se = run(["systemd-run", "--unit", "server-kit-" + jid, "--collect", "--quiet"] + env + cmd, 30)
        if code != 0:
            subprocess.Popen(cmd, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        subprocess.Popen(cmd, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    prune_jobs()
    return jid


def prune_jobs():
    for j in jobs()[KEEP_JOBS:]:
        shutil.rmtree(job_dir(j["id"]), ignore_errors=True)



def run_job(jid, action, arg=""):
    d = job_dir(jid)
    st = read_json(os.path.join(d, "status.json"), {}) or {"id": jid, "action": action, "title": TITLES.get(action, action)}
    st.update(state="running", pid=os.getpid(), t=time.time())
    write_json(os.path.join(d, "status.json"), st)
    logf = open(os.path.join(d, "log.txt"), "a", buffering=1)
    def log(m):
        logf.write(time.strftime("%H:%M:%S UTC ", time.gmtime()) + m + "\n")
    try:
        if action == "check":
            st["result"] = do_check(log)
        else:
            log("Recording the server's state before...")
            before = report()
            write_json(os.path.join(d, "before.json"), before)
            if action not in ("snapshot", "reboot"):
                label = {"restore": "Before going back", "kit": "Before installing a kit file", "app": "Before updating " + arg}.get(action, "Before: " + TITLES[action])
                if action == "kit" and st.get("kit_version"):
                    label = "Before installing kit %s" % st["kit_version"] + (": " + st["note"] if st.get("note") else "")
                m = snapshot(label, reason=jid)
                st["snapshot"] = m["id"]
                log("Saved this setup as a version (%s), to go back to if needed." % m["id"])
            if action == "snapshot":
                m = snapshot(arg or "Saved by hand", reason=jid)
                st["snapshot"] = m["id"]
                log("Saved version %s." % m["id"])
            elif action == "ubuntu":
                do_ubuntu(log)
            elif action == "reboot":
                st["state"] = "restarting"; st["boot_before"] = before.get("booted")
                write_json(os.path.join(d, "status.json"), st)
                do_reboot(log)
                return
            elif action == "umbrel":
                do_umbrel(log)
            elif action == "app":
                do_app(arg, log)
            elif action == "kit":
                do_kit(arg, log)
            elif action == "restore":
                restore(arg, log)
            log("Recording the server's state after...")
            finish_after(d, before)
        st["state"] = "done"
        log("Done.")
    except Exception as e:
        log("FAILED: %s" % e)
        st["state"] = "failed"; st["error"] = str(e)
        try:
            b = read_json(os.path.join(d, "before.json"))
            if b and not os.path.exists(os.path.join(d, "after.json")):
                finish_after(d, b)
        except Exception:
            pass
    finally:
        st["finished"] = now()
        write_json(os.path.join(d, "status.json"), st)
        logf.close()
        try:
            write_json(os.path.join(STATE, "last-check.json"), dict(read_json(os.path.join(STATE, "last-check.json"), {}) or {}, stale=True)) \
                if action not in ("check", "snapshot") and os.path.exists(os.path.join(STATE, "last-check.json")) else None
        except Exception:
            pass
        if action not in ("check", "snapshot", "reboot"):     # see what is still waiting now (a restart checks when back)
            try:
                subprocess.Popen([sys.executable, os.path.abspath(__file__), "auto-check"], stdin=subprocess.DEVNULL,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            except OSError:
                pass


def finish_after(d, before):
    after = report()
    write_json(os.path.join(d, "after.json"), after)
    ch = diff(before, after)
    write_json(os.path.join(d, "changes.json"), ch)


def job_info(jid):
    d = job_dir(jid)
    st = read_json(os.path.join(d, "status.json"))
    if not st:
        raise SystemExit("no such job")
    # a restart job finishes once the server is back: compare with the state before
    if st.get("state") == "restarting":
        r_now = None
        try:
            btime = int(re.search(r"^btime (\d+)", open("/proc/stat").read(), re.M).group(1))
        except Exception:
            btime = 0
        if btime and btime > st.get("t", 0):
            before = read_json(os.path.join(d, "before.json"))
            if before:
                finish_after(d, before)
            st["state"] = "done"; st["finished"] = now()
            write_json(os.path.join(d, "status.json"), st)
            with open(os.path.join(d, "log.txt"), "a") as f:
                f.write(time.strftime("%H:%M:%S UTC ", time.gmtime()) + "The server restarted and is back.\nDone.\n")
    try:
        log = open(os.path.join(d, "log.txt")).read()
    except OSError:
        log = ""
    ch = read_json(os.path.join(d, "changes.json"))
    after = read_json(os.path.join(d, "after.json"))
    info = dict(st, log=log[-20000:], changes=ch, changes_text=diff_text(ch) if ch is not None else "")
    if after or st.get("action") == "check":
        info["share"] = share_text(st, log, ch, after or report())
    return info


def share_text(st, log, ch, rep):
    """The report to share with whoever helps: what was done, what changed, how the server is now. No secrets."""
    parts = ["=== Server Kit update report ===",
             "Job: %s (%s), %s, started %s, finished %s (all times UTC)" % (st.get("title"), st.get("id"), st.get("state"), st.get("started"), st.get("finished", "")),
             "" if not st.get("error") else "Error: " + st["error"],
             "", "--- What changed ---", diff_text(ch) if ch is not None else "(no comparison for this job)",
             "", "--- The server now ---", report_summary(rep),
             "", "--- Log (last lines) ---", "\n".join(log.splitlines()[-80:])]
    text = "\n".join(p for p in parts if p is not None)
    return re.sub(r"(eyJ[A-Za-z0-9_\-]{20,})", "(hidden token)", text)


def state():
    notes = kit_notes(KIT_HOME)
    hist, by_snap = [], {}
    ensure_check_cron()
    for j in jobs()[:KEEP_JOBS]:
        h = dict((k, j.get(k)) for k in ("id", "title", "action", "arg", "state", "started", "finished", "error", "snapshot"))
        h["title"], h["note"] = kit_job_label(j, notes)
        hist.append(h)
        if j.get("snapshot") and j.get("action") == "kit":
            by_snap[j["snapshot"]] = h
    snaps = snapshots()
    for m in snaps:   # older saved versions just say "Before installing a kit file": name the kit
        h = by_snap.get(m.get("id"))
        if h and m.get("label") == "Before installing a kit file" and h["title"].startswith("Install kit "):
            m["label"] = "Before installing kit " + h["title"][12:] + (": " + h["note"] if h.get("note") else "")
    cur = current_job()
    if cur:
        cur = dict(cur)
        cur["title"], cur["note"] = kit_job_label(cur, notes)
    return {"check": drop_done_apps(read_json(os.path.join(STATE, "last-check.json"))), "job": cur, "checking": auto_check_running(),
            "check_every_h": CHECK_EVERY // 3600,
            "history": hist, "snapshots": snaps, "keep_auto": KEEP_AUTO, "versions": live_versions()}


def main(a):
    if not a:
        print(__doc__); return 1
    cmd = a[0]
    if cmd == "state":
        print(json.dumps(state()))
    elif cmd == "report":
        r = report()
        print(report_summary(r) if "--text" in a else json.dumps(r, indent=1))
    elif cmd == "start":
        print(json.dumps({"id": start(a[1], a[2] if len(a) > 2 else "")}))
    elif cmd == "job":
        print(json.dumps(job_info(a[1])))
    elif cmd == "keep":
        print(json.dumps(set_keep(a[1], a[2] == "on")))
    elif cmd == "delete":
        delete_snapshot(a[1]); print(json.dumps({"ok": True}))
    elif cmd == "auto-check":
        r = auto_check("--now" in a)
        print(json.dumps({"checked": bool(r), "why": (r or {}).get("auto")}))
    elif cmd == "lock":
        r = lock_status()
        if "--text" in a:
            print("Tested versions (versions.lock%s)" % (", made " + r["lock_made"] if r["lock_made"] else ""))
            for i in r["items"]:
                print("  %-22s %-24s %s" % (i["label"], i["running"] or "-", {"tested": "tested", "untested": "NOT TESTED (tested: %s)" % i["tested"],
                                                                         "unlisted": "not in the lock"}[i["state"]]))
        else:
            print(json.dumps(r))
    elif cmd == "guard":
        print(json.dumps(guard_info(a[1] if len(a) > 1 else "", "--fresh" in a)))
    elif cmd == "run-job":
        run_job(a[1], a[2], a[3] if len(a) > 3 else "")
    else:
        print(__doc__); return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except SystemExit as e:
        if isinstance(e.code, str):
            print(json.dumps({"error": e.code})); sys.exit(2)
        raise
