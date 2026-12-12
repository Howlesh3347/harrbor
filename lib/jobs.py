#!/usr/bin/env python3
"""Server Kit's one timer: every background job of the kit, run by a single cron line (kit 2.15).

Before 2.15 each part of the kit had its own cron file (Studio repair, the update check, the Cloudflare cache check,
Harrbor, the two document-editor repairs), and several of them started at the same
minute. Now each part leaves a small job file here and one runner, started by cron every 5 minutes, works through
the jobs that are due, one after another, at low priority:

    /etc/server-kit/jobs.d/<name>      {"every": minutes, "cmd": "...", "note": "..."}   (one per job)
    /etc/server-kit/jobs.py            this file (a copy, so it keeps working wherever the kit lives)
    /etc/cron.d/server-kit-jobs        the one cron line: */5 * * * *  (and once after a restart)
    /var/lib/server-kit/jobs/<name>    when each job last ran, and how it went
    /var/log/server-kit-jobs.log       one line per job run

A job that is still busy after two minutes (a Harrbor build, say) is left running on its own; the runner moves on
and does not start that job again until it has finished.

    python3 jobs.py add NAME MINUTES COMMAND [--note TEXT] [--old-cron PATH]   add or update a job
    python3 jobs.py remove NAME                                               remove a job
    python3 jobs.py has NAME                                                  exit 0 if the job exists
    python3 jobs.py list                                                      the jobs and their last run (JSON)
    python3 jobs.py migrate                                                   move the old cron files over
    python3 jobs.py run [--boot]                                              run the jobs that are due (cron)
"""
import fcntl, json, os, shutil, subprocess, sys, time

VERSION = "2.38.0"          # the kit's version: every part of the kit carries the same one (tools/set-version.py)

BASE = os.environ.get("SERVER_KIT_JOBS_BASE", "/etc/server-kit")
JOBS = os.path.join(BASE, "jobs.d")
RUNNER = os.path.join(BASE, "jobs.py")
CRON = os.environ.get("SERVER_KIT_JOBS_CRON", "/etc/cron.d/server-kit-jobs")
STATE = os.environ.get("SERVER_KIT_JOBS_STATE", "/var/lib/server-kit/jobs")
LOG = os.environ.get("SERVER_KIT_JOBS_LOG", "/var/log/server-kit-jobs.log")
LOCK = os.environ.get("SERVER_KIT_JOBS_LOCK", "/run/server-kit-jobs.lock")
WAIT = int(os.environ.get("SERVER_KIT_JOBS_WAIT", "120"))     # seconds a job may hold up the others


def _name_ok(n):
    return bool(n) and all(c.isalnum() or c in "-_" for c in n) and len(n) <= 60


def _write_if_changed(path, body, mode=0o644):
    try:
        if os.path.exists(path) and open(path).read() == body:
            return False
    except OSError:
        pass
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        f.write(body)
    os.chmod(tmp, mode)
    os.replace(tmp, path)
    return True


def ensure_runner():
    """The runner's own copy and its cron line."""
    me = os.path.abspath(__file__)
    if os.path.abspath(RUNNER) != me:
        _write_if_changed(RUNNER, open(me).read(), 0o755)
    if os.path.isdir(os.path.dirname(CRON)):
        _write_if_changed(CRON, "# Server Kit: the one timer for all of the kit's background jobs (%s)\n"
                                "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\n"
                                "*/5 * * * * root python3 %s run >/dev/null 2>&1\n"
                                "@reboot root sleep 120; python3 %s run --boot >/dev/null 2>&1\n" % (JOBS, RUNNER, RUNNER))


def add(name, every, cmd, note="", old_cron=None, boot=False):
    if not _name_ok(name):
        raise SystemExit("bad job name: %r" % name)
    every = max(5, int(every))
    path = os.path.join(JOBS, name)
    fresh = not os.path.exists(path)
    _write_if_changed(path, json.dumps({"every": every, "cmd": cmd, "note": note, "boot": bool(boot)}, indent=1) + "\n")
    ensure_runner()
    if fresh and every >= 60:      # a long-interval job starts one interval from now, not at the next tick
        st = _state(name)
        if not st.get("last"):
            st["last"] = time.time()
            _save_state(name, st)
    if old_cron and os.path.exists(old_cron):
        os.remove(old_cron)


# the kit's cron files before 2.15, and the job each one becomes
OLD_CRONS = [("/etc/cron.d/umbrel-studio-watch", "studio-repair", 5, "Studio auto-repair: service, app router, dashboard loading Studio", False),
             ("/etc/cron.d/copy-unlock-watch", "copy-unlock-repair", 10, "document editor: Copy stays allowed after updates", False),
             ("/etc/cron.d/auto-sync-watch", "auto-sync-repair", 10, "document editor plugins: put back after updates", False),
             ("/etc/cron.d/server-kit-check", "update-check", 15, "check for updates (Studio > Updates)", True),
             ("/etc/cron.d/server-kit-autocache", "cloudflare-autocache", 30, "Cloudflare automatic cache check", False),
             ("/etc/cron.d/harrbor", "harrbor", 360, "rebuild the Harrbor apps when Firefox or Harrbor changes", False)]


def migrate(crons=None):
    """Move the kit's old cron files over to the one timer (their command lines are kept as they are)."""
    moved = []
    for path, name, every, note, boot in (crons or OLD_CRONS):
        try:
            lines = open(path).read().splitlines()
        except OSError:
            continue
        cmd = None
        for ln in lines:
            parts = ln.split(None, 6)
            if len(parts) == 7 and not ln.startswith("#") and parts[5] == "root" and not parts[0].startswith("@"):
                cmd = parts[6]
                break
        if cmd:
            add(name, every, cmd, note, path, boot)
            moved.append(name)
    return moved


def remove(name):
    if _name_ok(name):
        for p in (os.path.join(JOBS, name), os.path.join(STATE, name)):
            if os.path.exists(p):
                os.remove(p)


def jobs():
    out = {}
    if os.path.isdir(JOBS):
        for n in sorted(os.listdir(JOBS)):
            if not _name_ok(n):
                continue
            try:
                j = json.load(open(os.path.join(JOBS, n)))
                if isinstance(j, dict) and j.get("cmd"):
                    out[n] = j
            except (OSError, ValueError):
                pass
    return out


def _state(name):
    try:
        return json.load(open(os.path.join(STATE, name)))
    except (OSError, ValueError):
        return {}


def _save_state(name, st):
    os.makedirs(STATE, exist_ok=True)
    _write_if_changed(os.path.join(STATE, name), json.dumps(st) + "\n", 0o600)


def _log(line):
    try:
        if os.path.exists(LOG) and os.path.getsize(LOG) > 1024 * 1024:     # keep the newest half
            keep = open(LOG, "rb").read()[-512 * 1024:]
            with open(LOG, "wb") as f:
                f.write(keep[keep.find(b"\n") + 1:])
        with open(LOG, "a") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + line + "\n")
    except OSError:
        pass


def _alive(pid):
    try:
        return bool(pid) and os.path.exists("/proc/%d" % int(pid)) and open("/proc/%d/stat" % int(pid)).read().split()[2] != "Z"
    except (OSError, ValueError, IndexError):
        return False


def run(boot=False):
    os.makedirs(os.path.dirname(LOCK) or ".", exist_ok=True)
    lk = open(LOCK, "w")
    try:
        fcntl.flock(lk, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return          # the previous tick is still working through its list
    pre = ["nice", "-n", "10"] + (["ionice", "-c3"] if shutil.which("ionice") else [])
    for name, j in jobs().items():
        st = _state(name)
        if st.get("pid") and _alive(st["pid"]):
            continue                                   # still busy from an earlier tick
        due = time.time() - float(st.get("last") or 0) >= int(j.get("every", 60)) * 60 - 30
        if not (due or (boot and j.get("boot"))):
            continue
        t0 = time.time()
        p = subprocess.Popen(pre + ["/bin/sh", "-c", j["cmd"]], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
        st.update({"last": t0, "pid": p.pid})
        _save_state(name, st)
        try:
            code = p.wait(WAIT)
            st.update({"pid": None, "code": code, "took": round(time.time() - t0, 1)})
            _log("%s: done in %.1f s (exit %d)" % (name, time.time() - t0, code))
        except subprocess.TimeoutExpired:
            st.update({"code": None, "took": None})
            _log("%s: still running after %d s, left to finish on its own (pid %d)" % (name, WAIT, p.pid))
        _save_state(name, st)


def main(argv):
    if not argv:
        print(__doc__.strip())
        return 0
    cmd = argv[0]
    if cmd == "add" and len(argv) >= 4:
        rest, note, old = argv[4:], "", None
        boot = "--boot" in rest
        if "--note" in rest:
            note = rest[rest.index("--note") + 1]
        if "--old-cron" in rest:
            old = rest[rest.index("--old-cron") + 1]
        add(argv[1], argv[2], argv[3], note, old, boot)
    elif cmd == "remove" and len(argv) == 2:
        remove(argv[1])
    elif cmd == "has" and len(argv) == 2:
        return 0 if argv[1] in jobs() else 1
    elif cmd == "migrate":
        m = migrate()
        print("moved to the one timer: " + (", ".join(m) if m else "nothing (already done)"))
    elif cmd == "list":
        print(json.dumps({n: dict(j, **{"state": _state(n)}) for n, j in jobs().items()}, indent=1))
    elif cmd == "run":
        run("--boot" in argv[1:])
    else:
        print(__doc__.strip())
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
