#!/usr/bin/env python3
"""Supercharge (was the AI Access Console): root access to the whole server through Umbrel's own AI agents (MCP)
connection and, if chosen, Umbrel's Terminal, while you allow it.

Kit 2.26: there is one way in for an AI: Umbrel's own MCP connection (Settings > AI agents). While Supercharge is
on, the app router adds root tools to that connection (supercharge.py) and, with the Terminal option, Umbrel's
Terminal opens a root shell on the server. Switching it on needs your 8-digit PIN; it switches itself off after the
time you picked. Switching it off never needs the PIN. Every action is written to the activity log.

Studio (Settings > AI agents > Supercharge) uses this file, and so does the command for the server:

    ai-console                 is it on? for how long? is a PIN set?
    ai-console off             switch it off now (also stops anything it is running)
    ai-console set-pin         choose a new PIN (no old PIN needed here: use this if you forgot it)
    ai-console reset           remove the PIN and switch off (Studio then asks for a new PIN)
    ai-console unlock          clear the 15-minute lock after too many wrong PINs
    ai-console on [minutes]    switch it on from the server (default 60)
    ai-console log [n]         the last n actions (default 30)

Reach the server from Windows PowerShell with:  ssh root@<server-ip>
Its state lives in /var/lib/umbrel-studio/ai-console (only root can read it); the PIN is stored as a salted hash.
"""
import fcntl
import getpass
import hashlib
import hmac
import json
import os
import re
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

VERSION = "2.37.0"
STATE_DIR = os.environ.get("AI_CONSOLE_STATE", "/var/lib/umbrel-studio/ai-console")
STATE = os.path.join(STATE_DIR, "state.json")
LOG = os.path.join(STATE_DIR, "activity.log")
JOBS = os.path.join(STATE_DIR, "jobs")
PIN_RE = re.compile(r"^\d{8}$")
KEY_PREFIX = "aac_"
MIN_MINUTES, MAX_MINUTES = 5, 12 * 60
MAX_TRIES, LOCK_SECONDS = 5, 15 * 60          # 5 wrong PINs in a row lock it for 15 minutes
FG_MAX = 90                                   # Cloudflare cuts requests at 100 s: longer work runs as a job
OUT_MAX = 256 * 1024                          # output returned per answer
FILE_MAX = 50 * 1024 * 1024
JOBS_KEPT = 60
ITER = 200_000
ENV = {"PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin", "HOME": "/root", "LANG": "C.UTF-8",
       "TERM": "dumb", "DEBIAN_FRONTEND": "noninteractive", "AI_CONSOLE": "1"}
_LOCK = threading.RLock()


# ------------------------------------------------------------------------------------------ state
def _ensure():
    os.makedirs(JOBS, mode=0o700, exist_ok=True)
    try:
        os.chmod(STATE_DIR, 0o700)
    except OSError:
        pass


class _Locked:
    """One change at a time, also between Studio and the ai-console command."""
    def __enter__(self):
        _LOCK.acquire()
        _ensure()
        self.fh = open(os.path.join(STATE_DIR, ".lock"), "a")
        fcntl.flock(self.fh, fcntl.LOCK_EX)
        return self

    def __exit__(self, *a):
        fcntl.flock(self.fh, fcntl.LOCK_UN)
        self.fh.close()
        _LOCK.release()


def _load():
    try:
        with open(STATE, encoding="utf-8") as f:
            s = json.load(f)
            if isinstance(s, dict):
                return s
    except (OSError, ValueError):
        pass
    return {}


def _save(s):
    _ensure()
    fd, tmp = tempfile.mkstemp(dir=STATE_DIR, prefix=".state-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(s, f, indent=1)
    os.chmod(tmp, 0o600)
    os.replace(tmp, STATE)


def log(who, what, detail="", code=None):
    _ensure()
    entry = {"t": int(time.time()), "who": str(who)[:80], "what": str(what)[:40], "detail": str(detail)[:2000]}
    if code is not None:
        entry["code"] = code
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(json.dumps(entry) + "\n")
    os.chmod(LOG, 0o600)
    try:   # keep the log to its last 3000 lines
        if os.path.getsize(LOG) > 1_500_000:
            lines = open(LOG, encoding="utf-8").read().splitlines()[-3000:]
            open(LOG, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    except OSError:
        pass


def read_log(n=50):
    try:
        lines = open(LOG, encoding="utf-8").read().splitlines()[-max(1, min(int(n), 1000)):]
    except (OSError, ValueError):
        return []
    out = []
    for line in reversed(lines):
        try:
            out.append(json.loads(line))
        except ValueError:
            pass
    return out


# ------------------------------------------------------------------------------------------ PIN
def _hash(pin, salt):
    return hashlib.pbkdf2_hmac("sha256", pin.encode(), bytes.fromhex(salt), ITER).hex()


def pin_problem(pin):
    """Why this can't be a PIN, or None."""
    if not isinstance(pin, str) or not PIN_RE.match(pin):
        return "the PIN must be exactly 8 digits"
    if len(set(pin)) == 1 or pin in "0123456789012345678" or pin in "9876543210987654321":
        return "pick a PIN that is harder to guess than %s" % pin
    return None


def _pin_ok(s, pin):
    p = s.get("pin")
    if not p or not isinstance(pin, str) or not PIN_RE.match(pin):
        return False
    return hmac.compare_digest(_hash(pin, p["salt"]), p["hash"])


def _locked_for(s):
    return max(0, int(s.get("locked_until", 0) - time.time()))


def _wrong(s, who):
    s["fails"] = int(s.get("fails", 0)) + 1
    if s["fails"] >= MAX_TRIES:
        s["locked_until"] = int(time.time()) + LOCK_SECONDS
        s["fails"] = 0
        log(who, "locked", "%d wrong PINs: locked for %d minutes" % (MAX_TRIES, LOCK_SECONDS // 60))
    _save(s)


class Refused(Exception):
    def __init__(self, msg, code=403):
        super().__init__(msg)
        self.code = code


def set_pin(new, old=None, who="", force=False):
    """Choose a PIN. Needs the current PIN when one is set, unless force (the server's own command)."""
    problem = pin_problem(new)
    if problem:
        raise Refused(problem, 400)
    with _Locked():
        s = _load()
        if s.get("pin") and not force:
            wait = _locked_for(s)
            if wait:
                raise Refused("too many wrong PINs: try again in %d minutes" % (wait // 60 + 1), 429)
            if not PIN_RE.match(old or ""):
                raise Refused("enter your current 8-digit PIN", 400)
            if not _pin_ok(s, old or ""):
                _wrong(s, who)
                log(who, "pin refused", "wrong current PIN")
                raise Refused("the current PIN is not right")
        salt = secrets.token_hex(16)
        had = bool(s.get("pin"))
        s["pin"] = {"salt": salt, "hash": _hash(new, salt), "set": int(time.time())}
        s["fails"] = 0
        s.pop("locked_until", None)
        _save(s)
    log(who, "pin changed" if had else "pin created", "on the server" if force else "")
    return status()


# ------------------------------------------------------------------------------------------ on / off
OPTS_DEFAULT = {"mcp": True, "terminal": False}     # what Supercharge opens up while it is on


def _opts(s):
    o = dict(OPTS_DEFAULT)
    for k, v in (s.get("opts") or {}).items():
        if k in o:
            o[k] = bool(v)
    return o


def set_options(who="", **kw):
    """Turn the parts of Supercharge on or off (signed-in owner; they only take effect while it is on)."""
    with _Locked():
        s = _load()
        o = _opts(s)
        changed = []
        for k, v in kw.items():
            if k in o and v is not None and bool(v) != o[k]:
                o[k] = bool(v)
                changed.append("%s %s" % ({"mcp": "AI agents", "terminal": "Terminal"}[k], "on" if v else "off"))
        s["opts"] = o
        _save(s)
    if changed:
        log(who, "options", ", ".join(changed))
    return status()


def active(part):
    """Is Supercharge on, with this part (mcp or terminal) chosen?"""
    st = status()
    return bool(st["on"] and st["opts"].get(part))


def _is_on(s):
    return bool(s.get("key")) and s.get("on_until", 0) > time.time()


def status(with_key=False):
    with _Locked():
        s = _load()
        expired = bool(s.get("key")) and s.get("on_until", 0) <= time.time()
    if expired:
        turn_off("timer", reason="time ran out")
        with _Locked():
            s = _load()
    on = _is_on(s)
    st = {"on": on, "until": int(s.get("on_until", 0)) if on else 0, "left": max(0, int(s.get("on_until", 0) - time.time())) if on else 0,
          "since": int(s.get("on_since", 0)) if on else 0, "by": s.get("on_by", "") if on else "",
          "pin_set": bool(s.get("pin")), "locked": _locked_for(s), "running": len(running_jobs()),
          "version": VERSION, "max_minutes": MAX_MINUTES, "opts": _opts(s)}
    if with_key and on:
        st["key"] = s["key"]
    return st


def check_pin(pin, who="", what="PIN check"):
    """kit 2.30: the owner's PIN guards more than Supercharge (the Android signing key download). Same tries and
    lock as switching Supercharge on; every attempt is in Activity."""
    with _Locked():
        s = _load()
        if not s.get("pin"):
            raise Refused("create a PIN first (Settings > AI agents > Supercharge)", 409)
        if not isinstance(pin, str) or not PIN_RE.match(pin):
            raise Refused("enter your 8-digit PIN", 400)
        wait = _locked_for(s)
        if wait:
            raise Refused("too many wrong PINs: try again in %d minutes" % (wait // 60 + 1), 429)
        if not _pin_ok(s, pin):
            _wrong(s, who)
            log(who, what + " refused", "wrong PIN")
            raise Refused("wrong PIN" + ("" if not _locked_for(s) else ": locked for 15 minutes"))
        s["fails"] = 0
        _save(s)
    log(who, what, "PIN accepted")
    return True


def turn_on(pin, minutes, who="", force=False):
    try:
        minutes = int(minutes)
    except (TypeError, ValueError):
        raise Refused("pick how long it stays on", 400)
    minutes = max(MIN_MINUTES, min(MAX_MINUTES, minutes))
    with _Locked():
        s = _load()
        if not force:
            if not s.get("pin"):
                raise Refused("create a PIN first", 409)
            if not isinstance(pin, str) or not PIN_RE.match(pin):
                raise Refused("enter your 8-digit PIN", 400)
            wait = _locked_for(s)
            if wait:
                raise Refused("too many wrong PINs: try again in %d minutes" % (wait // 60 + 1), 429)
            if not _pin_ok(s, pin):
                _wrong(s, who)
                left = MAX_TRIES - int(s.get("fails", 0)) if not s.get("locked_until") or not _locked_for(s) else 0
                log(who, "on refused", "wrong PIN")
                raise Refused("wrong PIN" + (" (%d more tries before a 15-minute lock)" % left if left else ": locked for 15 minutes"))
        extend = _is_on(s)
        if not extend:
            s["key"] = KEY_PREFIX + secrets.token_urlsafe(30)
            s["on_since"] = int(time.time())
        s["on_until"] = int(time.time()) + minutes * 60
        s["on_by"] = who
        s["fails"] = 0
        s.pop("locked_until", None)
        _save(s)
    log(who, "on", ("extended: " if extend else "") + "for %d minutes" % minutes)
    return status()


def turn_off(who="", reason=""):
    with _Locked():
        s = _load()
        was_on = bool(s.get("key"))
        s["key"] = None
        s["on_until"] = 0
        _save(s)
    stopped = 0
    for j in running_jobs():
        if kill_job(j["id"], who="", quiet=True):
            stopped += 1
    if was_on or stopped:
        log(who, "off", (reason or "switched off") + ("; stopped %d running job(s)" % stopped if stopped else ""))
    return {"on": False, "stopped": stopped}


def reset(who="server"):
    turn_off(who, reason="PIN removed")
    with _Locked():
        s = _load()
        s.pop("pin", None)
        s["fails"] = 0
        s.pop("locked_until", None)
        _save(s)
    log(who, "pin removed", "on the server")


def unlock(who="server"):
    with _Locked():
        s = _load()
        s["fails"] = 0
        s.pop("locked_until", None)
        _save(s)
    log(who, "unlocked", "wrong-PIN lock cleared on the server")


def key_ok(key):
    if not key or not key.startswith(KEY_PREFIX):
        return False
    with _Locked():
        s = _load()
    return _is_on(s) and hmac.compare_digest(str(s.get("key")), key)


def is_on():
    return status()["on"]


# ------------------------------------------------------------------------------------------ commands
def _tail(b):
    b = b or b""
    cut = len(b) > OUT_MAX
    return b[-OUT_MAX:].decode("utf-8", "replace"), cut


def run(cmd, who="", timeout=60, cwd=None, background=False):
    if not isinstance(cmd, str) or not cmd.strip():
        raise Refused("no command", 400)
    if len(cmd) > 200_000:
        raise Refused("command too long (write a script file first)", 400)
    cwd = cwd or "/root"
    if not os.path.isdir(cwd):
        raise Refused("no folder %s" % cwd, 400)
    if background:
        return start_job(cmd, who, cwd)
    try:
        timeout = max(1, min(FG_MAX, int(timeout or 60)))
    except (TypeError, ValueError):
        timeout = 60
    t0 = time.time()
    p = subprocess.Popen(["bash", "-lc", cmd], cwd=cwd, env=ENV, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, start_new_session=True)
    try:
        out, _ = p.communicate(timeout=timeout)
        code, timed_out = p.returncode, False
    except subprocess.TimeoutExpired:
        _kill_group(p.pid)
        out, _ = p.communicate()
        code, timed_out = -9, True
    text, cut = _tail(out)
    secs = round(time.time() - t0, 2)
    log(who, "run", cmd, code)
    res = {"code": code, "output": text, "truncated": cut, "seconds": secs}
    if timed_out:
        res["timed_out"] = True
        res["hint"] = "stopped after %d s; run longer work with \"background\": true and read it with /job" % timeout
    return res


def _kill_group(pid):
    try:
        os.killpg(pid, signal.SIGTERM)
        time.sleep(0.5)
        os.killpg(pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError, OSError):
        pass


def _job_dir(jid):
    if not re.match(r"^j\d{8}-\d{6}-[a-f0-9]{4}$", jid or ""):
        raise Refused("bad job id", 400)
    return os.path.join(JOBS, jid)


def _write_json(path, obj):
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".tmp-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(obj, f)
    os.replace(tmp, path)


def start_job(cmd, who, cwd="/root"):
    _ensure()
    jid = time.strftime("j%Y%m%d-%H%M%S-") + secrets.token_hex(2)
    d = os.path.join(JOBS, jid)
    os.makedirs(d, mode=0o700)
    out = open(os.path.join(d, "output.txt"), "wb")
    # the job's exit code lands in a file, so it is known even if Studio restarts while it runs
    wrapped = "( %s\n) ; echo $? > %s" % (cmd, shlex_quote(os.path.join(d, "exit")))
    p = subprocess.Popen(["bash", "-lc", wrapped], cwd=cwd, env=ENV, stdin=subprocess.DEVNULL, stdout=out,
                         stderr=subprocess.STDOUT, start_new_session=True)
    out.close()
    _write_json(os.path.join(d, "job.json"), {"id": jid, "cmd": cmd, "who": who, "pid": p.pid, "started": int(time.time())})
    threading.Thread(target=p.wait, daemon=True).start()     # reap it when it ends
    log(who, "job", cmd)
    _prune_jobs()
    return {"job": jid, "state": "running"}


def shlex_quote(s):
    return "'" + s.replace("'", "'\"'\"'") + "'"


def job(jid, offset=0):
    d = _job_dir(jid)
    try:
        meta = json.load(open(os.path.join(d, "job.json"), encoding="utf-8"))
    except (OSError, ValueError):
        raise Refused("no such job", 404)
    path = os.path.join(d, "output.txt")
    size = os.path.getsize(path) if os.path.exists(path) else 0
    try:
        offset = max(0, min(int(offset or 0), size))
    except (TypeError, ValueError):
        offset = 0
    with open(path, "rb") as f:
        f.seek(offset)
        chunk = f.read(OUT_MAX)
    code = None
    try:
        code = int(open(os.path.join(d, "exit")).read().strip())
    except (OSError, ValueError):
        pass
    alive = code is None and os.path.exists("/proc/%d" % meta["pid"])
    state = "running" if alive else ("done" if code == 0 else ("stopped" if meta.get("stopped") or code is None else "failed"))
    return {"job": jid, "state": state, "code": code, "cmd": meta["cmd"], "started": meta["started"],
            "output": chunk.decode("utf-8", "replace"), "from": offset, "next": offset + len(chunk), "size": size}


def running_jobs():
    out = []
    try:
        names = sorted(os.listdir(JOBS))
    except OSError:
        return out
    for jid in names:
        d = os.path.join(JOBS, jid)
        if os.path.exists(os.path.join(d, "exit")):
            continue
        try:
            meta = json.load(open(os.path.join(d, "job.json"), encoding="utf-8"))
        except (OSError, ValueError):
            continue
        if os.path.exists("/proc/%d" % meta.get("pid", 0)) and not meta.get("stopped"):
            out.append(meta)
    return out


def kill_job(jid, who="", quiet=False):
    d = _job_dir(jid)
    try:
        meta = json.load(open(os.path.join(d, "job.json"), encoding="utf-8"))
    except (OSError, ValueError):
        raise Refused("no such job", 404)
    if os.path.exists(os.path.join(d, "exit")):
        return False
    _kill_group(meta["pid"])
    meta["stopped"] = True
    _write_json(os.path.join(d, "job.json"), meta)
    if not quiet:
        log(who, "job stopped", jid)
    return True


def _prune_jobs():
    try:
        names = sorted(os.listdir(JOBS))
    except OSError:
        return
    for jid in names[:-JOBS_KEPT]:
        d = os.path.join(JOBS, jid)
        if not os.path.exists(os.path.join(d, "exit")):
            continue
        shutil.rmtree(d, ignore_errors=True)


# ------------------------------------------------------------------------------------------ files
def _abs(path):
    if not isinstance(path, str) or not path.startswith("/") or "\x00" in path:
        raise Refused("give the full path, starting with /", 400)
    return os.path.normpath(path)


def read_file(path, who=""):
    p = _abs(path)
    if not os.path.isfile(p):
        raise Refused("no such file: %s" % p, 404)
    if os.path.getsize(p) > FILE_MAX:
        raise Refused("that file is bigger than 50 MB; use /run with head, tail or grep", 413)
    with open(p, "rb") as f:
        data = f.read()
    log(who, "read", p)
    return data


def write_file(path, data, who="", mode=None):
    p = _abs(path)
    if len(data) > FILE_MAX:
        raise Refused("over 50 MB", 413)
    os.makedirs(os.path.dirname(p) or "/", exist_ok=True)
    keep = None
    if os.path.exists(p):
        keep = os.stat(p).st_mode & 0o7777
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(p) or "/", prefix=".ai-console-")
    with os.fdopen(fd, "wb") as f:
        f.write(data)
    os.chmod(tmp, int(mode, 8) if isinstance(mode, str) and re.match(r"^[0-7]{3,4}$", mode) else (keep if keep is not None else 0o644))
    os.replace(tmp, p)
    log(who, "write", "%s (%d bytes)" % (p, len(data)))
    return {"ok": True, "path": p, "bytes": len(data)}


# ------------------------------------------------------------------------------------------ guide
def guide(base=""):
    """How an AI gets in: through Umbrel's own MCP connection; Supercharge adds the root tools."""
    return """SUPERCHARGE (ROOT ACCESS FOR AI AGENTS)
There is one way in for an AI agent: Umbrel's own MCP connection. The owner adds it in Settings > AI agents
(MCP) and gives the agent a token; the address is https://<dashboard>/mcp.
While the owner has Supercharge on (it needs their PIN and switches itself off at the time they picked), that same
connection also offers these tools, which act as root on the whole server (Ubuntu with Docker; umbrelOS runs in
the Docker container "umbrel"):

  server_run          run a shell command (at most %d s; use background for longer work)
  server_job          a background job's state and output
  server_job_stop     stop a background job
  server_read_file    read a file
  server_write_file   write a file
  server_status       is Supercharge on, until when

The owner's rules: explain what you are about to do; ask before deleting data, before changing Cloudflare, and
before anything that can't be undone; never ask for or type passwords.
""" % FG_MAX


# ------------------------------------------------------------------------------------------ command line
def _fmt_left(sec):
    h, m = divmod(max(0, sec) // 60, 60)
    return ("%d h %d min" % (h, m)) if h else ("%d min" % max(1, m))


def _ask_pin(prompt):
    while True:
        a = getpass.getpass(prompt)
        problem = pin_problem(a)
        if problem:
            print("  " + problem)
            continue
        if getpass.getpass("Type it again: ") != a:
            print("  the two did not match, try again")
            continue
        return a


def main(argv):
    if os.geteuid() != 0 and not os.environ.get("AI_CONSOLE_STATE"):
        print("Run it as root (on the server: sudo ai-console ...)")
        return 1
    cmd = argv[0] if argv else "status"
    try:
        if cmd in ("status", "s"):
            st = status()
            print("AI Access Console: " + ("ON, switches off at %s (%s left)" % (time.strftime("%H:%M", time.localtime(st["until"])), _fmt_left(st["left"])) if st["on"] else "off"))
            print("PIN: " + ("set" if st["pin_set"] else "not set yet (ai-console set-pin)"))
            if st["locked"]:
                print("Locked after wrong PINs for %s more (ai-console unlock clears it)" % _fmt_left(st["locked"]))
            if st["running"]:
                print("Running jobs: %d" % st["running"])
        elif cmd == "off":
            r = turn_off("server", reason="switched off on the server")
            print("Switched off." + (" Stopped %d running job(s)." % r["stopped"] if r["stopped"] else ""))
        elif cmd in ("set-pin", "pin"):
            pin = _ask_pin("New 8-digit PIN (not shown while typing): ")
            set_pin(pin, who="server", force=True)
            print("PIN saved. Use it in Studio > AI Access to switch the console on.")
        elif cmd == "reset":
            reset()
            print("PIN removed and console switched off. Studio will ask you to create a new PIN.")
        elif cmd == "unlock":
            unlock()
            print("Wrong-PIN lock cleared.")
        elif cmd == "on":
            st = turn_on(None, argv[1] if len(argv) > 1 else 60, who="server", force=True)
            print("ON until %s. AI agents connected through Umbrel's AI agents (MCP) now have root tools." % time.strftime("%H:%M", time.localtime(st["until"])))
        elif cmd == "log":
            n = int(argv[1]) if len(argv) > 1 and argv[1].isdigit() else 30
            for e in reversed(read_log(n)):
                print("%s  %-14s %-12s %s%s" % (time.strftime("%d %b %H:%M:%S", time.localtime(e["t"])), e.get("who", "")[:14],
                                                e.get("what", ""), e.get("detail", "")[:160].replace("\n", " "),
                                                "  [exit %s]" % e["code"] if "code" in e else ""))
        elif cmd in ("help", "-h", "--help"):
            print(__doc__)
        else:
            print(__doc__)
            return 1
    except Refused as e:
        print("Not done: %s" % e)
        return 1
    except (KeyboardInterrupt, EOFError):
        print("\nCancelled.")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
