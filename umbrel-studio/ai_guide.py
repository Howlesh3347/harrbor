#!/usr/bin/env python3
"""The guide for any AI (kit 2.33): one Markdown document that explains this whole setup to an AI assistant.

Studio > Supercharge > "Guide for any AI" downloads it (GET /studio/api/ai/guide-doc, dashboard login). It is
made fresh each time: a written overview of how everything fits together, this server's live state (versions,
apps, modules, jobs, backups, Harrbor, Supercharge), the rules the owner works by, Studio's API, and then the
kit's own technical handover and developer notes in full.

It never carries a secret: no passwords, PINs, tokens, keys or the backup password. Whatever text goes in passes
through scrub() last, which takes out anything shaped like a token or a key, even inside quoted documentation.

    python3 ai_guide.py [kit-dir]        print the guide (the same text Studio offers)
"""
import datetime
import json
import os
import re
import subprocess
import time
import sys

VERSION = "2.37.2"

KIT_DIRS = [os.environ.get("SERVER_KIT_DIR", ""), "/opt/server-kit", "/root/server-kit"]

SECRET_PATTERNS = [
    (re.compile(r"umbrelmcp_[0-9a-zA-Z_]{8,}"), "umbrelmcp_[removed]"),
    (re.compile(r"\bhk_[0-9a-f]{16,}"), "hk_[removed]"),
    (re.compile(r"\beyJ[A-Za-z0-9_\-]{20,}(\.[A-Za-z0-9_\-]+)*"), "[token removed]"),
    (re.compile(r"(?i)(bearer\s+)[A-Za-z0-9._\-]{16,}"), r"\1[removed]"),
    (re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----"), "[private key removed]"),
    (re.compile(r"(?i)\b(token|secret|password|passwd|api[_-]?key|access[_-]?key|secret[_-]?key)(\s*[=:]\s*[\"']?)([A-Za-z0-9+/_\-]{16,})"),
     r"\1\2[removed]"),
]


def scrub(text):
    for rx, rep in SECRET_PATTERNS:
        text = rx.sub(rep, text)
    return text


def kit_dir(given=""):
    for d in [given] + KIT_DIRS:
        if d and os.path.isfile(os.path.join(d, "setup.sh")):
            return d
    return ""


def _run(cmd, timeout=20):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.stdout if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


MOD_CACHE = os.environ.get("AI_GUIDE_MOD_CACHE", "/var/lib/server-kit/ai-guide-modules.json")
MOD_TTL = 3600


def modules(kit):
    """setup.sh modules --json runs every module's check (about 30 s on a live server), so the result is kept for an
    hour; when it fails, the installed-module markers (instant) stand in."""
    try:
        if time.time() - os.path.getmtime(MOD_CACHE) < MOD_TTL:
            with open(MOD_CACHE) as f:
                return json.load(f)
    except (OSError, ValueError):
        pass
    mods = _json(["bash", os.path.join(kit, "setup.sh"), "modules", "--json"], 60)
    if isinstance(mods, dict):
        mods = mods.get("modules")
    if isinstance(mods, list) and mods:
        try:
            os.makedirs(os.path.dirname(MOD_CACHE), exist_ok=True)
            tmp = MOD_CACHE + ".tmp"
            with open(tmp, "w") as f:
                json.dump(mods, f)
            os.replace(tmp, MOD_CACHE)
        except OSError:
            pass
        return mods
    mdir = os.environ.get("SERVER_KIT_MODULE_DIR", "/var/lib/server-kit/modules")
    try:
        return [{"id": n, "state": "installed " + open(os.path.join(mdir, n)).read().strip()} for n in sorted(os.listdir(mdir))]
    except OSError:
        return []


def shift_headings(t):
    """Markdown headings one level down, but not '#' lines inside ``` code blocks (shell comments)."""
    out, fence = [], False
    for line in t.split("\n"):
        if line.lstrip().startswith("```"):
            fence = not fence
        elif not fence and re.match(r"^#{1,5} ", line):
            line = "#" + line
        out.append(line)
    return "\n".join(out)


def _json(cmd, timeout=20):
    try:
        return json.loads(_run(cmd, timeout) or "null")
    except ValueError:
        return None


def _read(path, limit=400000):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read(limit)
    except OSError:
        return ""


def _conf(kit, key):
    for p in ("/etc/server-kit/server-kit.conf", os.path.join(kit, "saved-settings.conf")):
        m = re.search(r'(?m)^%s="?([^"\n]*)"?' % re.escape(key), _read(p, 100000))
        if m:
            return m.group(1)
    return ""


OVERVIEW = """\
## 1. The setup in one page

**The owner.** Talha runs a personal server that his small team also uses for documents. He is not a programmer:
he wants things to work, look polished, and be explained in plain words. He tests in the browser like a user and
expects the same from you.

**The machine.** A rented VPS (Contabo) running Ubuntu with Docker. **umbrelOS** (a home-server dashboard with an
app store) runs inside a Docker container named `umbrel`; its apps run as their own containers next to it. Umbrel's
data lives in `/opt/umbrel/data` (apps in `app-data/<app>`, the owner's files in `home`).

**The front door.** No ports are open to the internet for the dashboard. A **Cloudflare tunnel** (the `cloudflared`
Umbrel app) carries traffic for the dashboard domain and the team's document domains. The Umbrel **app router**
(`umbrel-app-router` service, `/opt/umbrel-studio/app_router.py`) sits in front of Umbrel's web UI and adds
Studio's script to every dashboard page, serves Studio's API, and routes the team domains to their apps.

**Umbrel Studio** (`/opt/umbrel-studio`, service `umbrel-studio`, Python standard library only) is the owner's
custom layer over Umbrel's UI: wallpapers and rotation, icons, themes, card transparency, layout, notices, the
Updates centre, Harrbor backups, the Apps tab (Harrbor builds), and Supercharge. Its front end is one file,
`static/studio.js`, injected into Umbrel's React UI; it finds Umbrel's own elements and adds to them without
forking Umbrel. Its settings and uploads are in `/opt/umbrel-studio/data`.

**The Server Kit** (`/opt/server-kit`, `setup.sh`) installs and repairs everything above on a fresh Ubuntu server.
It is modular: each feature is a *step file* in `steps/<installer>/NN-name.sh` that registers a module
(`register_step`, `module_info group= needs= desc=`), with a `check_<id>` (is it installed?) and `step_<id>` (install
or repair, safe to run again). `setup.sh` runs installers 1 (base server, Umbrel, Cloudflare) and 2 (custom parts),
or single modules. Python tools live in `lib/` (maintenance.py: updates and version lock; offsite.py: off-site
backup; harrbor.py: app builds; jobs.py: one timer for all scheduled jobs; cloudflare.py; wizard.py: the setup
wizard). `setup-windows/` builds **Harrbor Setup.exe**, which installs the kit on a new server from Windows over SSH
and opens the setup wizard in the owner's browser.

**Harrbor** is the owner's own app for Windows and Android: the dashboard in a bundled browser engine, with an
app-like window (a slide-down translucent bar on Windows, a movable edge tab on Android), notifications, sharing,
and in-place updates. It is built on the server by `lib/harrbor.py` in a Docker builder (`harrbor/build.sh`) and
downloaded from Studio > Apps. The engine is swappable: Firefox's (Gecko, GeckoView on Android) or Chromium
(Electron on Windows, Android System WebView on Android), chosen in Studio > Apps.

**Updates.** Umbrel's docker build cannot update itself; apps update only when the owner presses Update. Tested app
versions are recorded in `versions.lock` (kit root); Studio's update guard warns before an app moves past its tested
version. `lib/maintenance.py` runs update checks, kit installs (uploaded zip, Studio > Updates) and saved versions
(snapshots) before risky changes.

**Backups.** `lib/offsite.py` saves the whole server's data every night with **restic**, encrypted with the owner's
backup password, to a **Hetzner Storage Box** over SFTP (port 23, the server's own SSH key) or to S3-compatible
storage. Databases are dumped first. Restores copy into Files > Restored from backup. Secrets live in
`/root/.server-kit` (root only) and are part of the backup.

**AI access (how you got here).** Umbrel's own MCP server (Settings > AI agents) is the only way in for AI agents.
While the owner switches **Supercharge** on (PIN, time-limited), the same MCP connection also offers root tools on
the host: run commands, background jobs, read/write/patch files, file upload/download over HTTP. When you hit a
limit of these tools, say why, and suggest (or make) an upgrade to Supercharge so it does not happen again.
"""

RULES = """\
## 3. How the owner wants work done

- Use the MCP connection (Supercharge) for everything on the server first. Fall back to other access only when it
  cannot do something, and say why.
- Every change comes with **regression tests** (failures say what broke and where) and a **created or updated
  module** (a step file) so a fresh install gets it too. Update CHANGELOG.md and the handover notes.
- Test like a user: click through the dashboard in a browser, try edge cases (empty, zero, maximum), fix what you
  find before reporting.
- Kit file names and Studio's version use the same number (`tools/set-version.py X`); each kit file handed over
  gets a short description of what it does or changed.
- Explain before acting. Ask before deleting data, changing Cloudflare, or anything that cannot be undone. Never
  ask for, type or copy passwords, PINs, tokens or keys; the owner types those himself.
- Keep it simple and remove what is no longer used rather than leaving it switched off.
"""


def live_state(kit):
    out = ["## 2. This server right now", ""]
    kv = re.search(r'KIT_VERSION="([^"]+)"', _read(os.path.join(kit, "setup.sh"), 20000)) if kit else None
    rows = [("Server Kit", kv.group(1) if kv else "unknown"), ("Studio", VERSION)]
    for k, label in (("DASH_DOMAIN", "Dashboard domain"), ("CLOUD_DOMAIN", "Team Nextcloud domain"), ("OFFICE_HOST", "Document editor host"),
                     ("TUNNEL_NAME", "Cloudflare tunnel name"), ("SERVER_IP", "Server IP")):
        v = _conf(kit, k)
        if v:
            rows.append((label, v))
    out += ["| | |", "|---|---|"] + ["| %s | %s |" % r for r in rows] + [""]
    if kit:
        lock = _run([sys.executable, os.path.join(kit, "lib", "maintenance.py"), "lock", "--text"], 30).strip()
        if lock:
            out += ["**Tested versions (versions.lock):**", "", "```", lock, "```", ""]
        mods = modules(kit)
        if isinstance(mods, list) and mods:
            out += ["**Kit modules:**", "", "| Module | Group | Installed | What it does |", "|---|---|---|---|"]
            for m in mods:
                if isinstance(m, dict):
                    out.append("| %s | %s | %s | %s |" % (m.get("id", ""), m.get("group", ""), m.get("state", m.get("installed", "")),
                                                           str(m.get("desc", "")).replace("|", "/")))
            out.append("")
        jobs = _json([sys.executable, os.path.join(kit, "lib", "jobs.py"), "list"], 20)
        if isinstance(jobs, dict) and jobs:
            out += ["**Scheduled jobs (one timer, lib/jobs.py):**", ""]
            for name, j in sorted(jobs.items()):
                if isinstance(j, dict):
                    out.append("- `%s`, every %s min: %s" % (name, j.get("minutes", "?"), j.get("note", "")))
            out.append("")
        off = _json([sys.executable, os.path.join(kit, "lib", "offsite.py"), "state"], 30)
        if isinstance(off, dict):
            if off.get("connected"):
                where = off.get("host") or off.get("bucket") or "a test folder"
                out += ["**Off-site backup:** connected (%s, %s); last good backup %s; %d versions kept; nightly %s." % (
                    off.get("kind", ""), where, off.get("last_ok") or "none yet", len(off.get("versions") or []),
                    "on" if off.get("nightly") else "off"), ""]
            else:
                out += ["**Off-site backup:** not connected.", ""]
        hb = _json([sys.executable, os.path.join(kit, "lib", "harrbor.py"), "state"], 30)
        if isinstance(hb, dict):
            s, st = hb.get("settings") or {}, hb.get("state") or {}
            out += ["**Harrbor:** engine setting %s (last build: %s %s), build %s, auto-rebuild %s." % (
                s.get("engine", "?"), st.get("engine_name", ""), st.get("engine_version", ""), st.get("build", "?"),
                "on" if s.get("auto") else "off"), ""]
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import supercharge
        names = [t.get("name") for t in getattr(supercharge, "TOOLS", []) if isinstance(t, dict)]
        if names:
            out += ["**Supercharge MCP tools:** " + ", ".join("`%s`" % n for n in names), ""]
    except Exception:
        pass
    return "\n".join(out)


def studio_api():
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        src = _read(os.path.join(os.path.dirname(os.path.abspath(__file__)), "server.py"), 60000)
        doc = re.search(r'"""([\s\S]*?)"""', src)
        return "## 4. Studio's API (from server.py)\n\n```\n%s\n```\n" % doc.group(1).strip() if doc else ""
    except Exception:
        return ""


def build(kit=""):
    kit = kit_dir(kit)
    when = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    parts = ["# Guide for any AI: Talha's server, Umbrel Studio, the Server Kit and Harrbor", "",
             "Made by Umbrel Studio %s on %s. Give this whole file to an AI assistant before asking it for help with "
             "this setup. It explains how everything fits together, what is running right now, how the owner wants "
             "work done, and then the full technical handover. It contains no passwords, PINs, tokens or keys." % (VERSION, when),
             "", "Contents: 1 the setup in one page · 2 this server right now · 3 how the owner wants work done · "
             "4 Studio's API · 5 how an AI connects · 6 technical handover · 7 developer notes", "",
             OVERVIEW, live_state(kit), "", RULES, studio_api()]
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import ai_console
        parts.append("## 5. How an AI connects\n\n```\n%s```\n" % ai_console.guide())
    except Exception:
        pass
    if kit:
        for title, name in (("6. Technical handover (HANDOVER-technical.md)", "HANDOVER-technical.md"),
                            ("7. Developer notes (DEVELOPING.md)", "DEVELOPING.md")):
            t = _read(os.path.join(kit, name))
            if t:
                t = shift_headings(t)   # one level down under our heading
                parts += ["## " + title, "", t, ""]
    return scrub("\n".join(parts)).rstrip() + "\n"


if __name__ == "__main__":
    sys.stdout.write(build(sys.argv[1] if len(sys.argv) > 1 else ""))
