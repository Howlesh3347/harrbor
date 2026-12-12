#!/usr/bin/env python3
"""Off-site backup: the whole server's data, encrypted, to a Hetzner Storage Box (SFTP) or Hetzner Object Storage
(or any S3 bucket), with restic.

    offsite.py state                  what the Backups window shows (JSON; never a key or the password)
    offsite.py setup                  connect (JSON on stdin). S3: endpoint, bucket, key, secret, password.
                                      Storage Box (kit 2.30): kind "storagebox", host, user, box_password, password. The
                                      box password is used once, to put the server's own SSH key on the box
                                      (install-ssh-key); it is never saved. A new bucket or box is set up, an existing
                                      one is opened with the password. Nothing is saved unless it works.
    offsite.py run [reason]           back up now (one at a time; the nightly job calls this)
    offsite.py kick [reason]          the same, in the background
    offsite.py versions               the saved versions (refreshes the list)
    offsite.py restore-files <version> <folder>...   copy folders from a version into Files > Home > Restored
    offsite.py forget                 disconnect (the bucket and its versions stay; reconnect with the password)

What's in a version: every app's data (Umbrel's app-data), Files (Home), Umbrel's own settings and database, Studio's
looks and pictures, the kit's state and secrets. Databases are dumped first (Postgres, MariaDB/MySQL, found by their
container image), so the copy is consistent; their raw folders are left out. Left out as well: what an app makes
again by itself (Immich's model cache, Redis). Not in it: Ubuntu, Docker, Umbrel and the kit's code (the installer
puts those back).

Kept: 7 daily, 4 weekly and 6 monthly versions. Only changes are uploaded (restic deduplicates), and everything is
encrypted with your password before it leaves the server: without the password nobody can open the backups,
including us. Keep it in your password manager.
"""
import fcntl
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import time

VERSION = "2.38.1"          # the kit's version: every part of the kit carries the same one (tools/set-version.py)
STATE = os.environ.get("SERVER_KIT_STATE", "/var/lib/server-kit")
SECRETS = os.environ.get("SERVER_KIT_SECRETS", "/root/.server-kit")
UMBREL_DIR = os.environ.get("UMBREL_DIR", "/opt/umbrel")
STUDIO_HOME = os.environ.get("STUDIO_HOME_DIR", "/opt/umbrel-studio")
CONF = os.environ.get("SERVER_KIT_CONF", "/etc/server-kit.conf")
RESTIC = os.environ.get("OFFSITE_RESTIC", "restic")
DOCKER = os.environ.get("OFFSITE_DOCKER", "docker")
SSH = os.environ.get("OFFSITE_SSH", "ssh")
KEYGEN = os.environ.get("OFFSITE_SSH_KEYGEN", "ssh-keygen")
CRON = os.environ.get("OFFSITE_CRON", "/etc/cron.d/server-offsite")
DATA = os.path.join(UMBREL_DIR, "data")
HOME = os.path.join(DATA, "home")
SDIR = os.path.join(SECRETS, "offsite")          # repo.json, secret, password (0600, root only)
ODIR = os.path.join(STATE, "offsite")
DUMPS = os.path.join(ODIR, "dumps")
OSTATE = os.path.join(ODIR, "state.json")
PROGRESS = os.path.join(ODIR, "progress.json")
LOG = os.path.join(ODIR, "last-run.log")
LOCKF = os.path.join(ODIR, "run.lock")
KEEP = ["--keep-daily", "7", "--keep-weekly", "4", "--keep-monthly", "6"]
RESTORED = "Restored from backup"
# the pieces of a version, by the folder the restore list shows them as
PARTS = [
    ("Files", HOME),
    ("Apps", os.path.join(DATA, "app-data")),
    ("Umbrel settings", os.path.join(ODIR, "umbrel")),
    ("Databases", DUMPS),
    ("Studio", os.path.join(STUDIO_HOME, "data")),
    ("Server Kit", STATE),
    ("Secrets", SECRETS),
]
EXCLUDE = [
    os.path.join(DATA, "app-data", "*", "data", "model-cache"),     # Immich's machine-learning models (downloaded again)
    os.path.join(DATA, "app-data", "*", "data", "redis"),           # caches
    os.path.join(DATA, "app-data", "*", "data", "*", "redis"),
    SDIR,                                                           # the backup's own key and password
    os.path.join(ODIR, "cache"),                                    # restic's own cache
    os.path.join(STATE, "installers", "*.tmp"),
]
ENDPOINT = re.compile(r"^[a-z0-9][a-z0-9.-]{1,120}[a-z0-9](:\d{2,5})?$")
BUCKET = re.compile(r"^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$")
BOXHOST = re.compile(r"^[a-z0-9][a-z0-9.-]{1,120}\.[a-z]{2,}$")
BOXUSER = re.compile(r"^[a-z0-9][a-z0-9_-]{0,31}$")
BOXKEY = "storagebox_ed25519"                   # in SDIR: the server's own key for the box (0600)
BOXPORT = "23"                                  # Hetzner Storage Box: SSH/SFTP with keys is on port 23


def now():
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def read_json(path, default=None):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write_json(path, data, mode=0o644):
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, indent=1)
    os.replace(tmp, path)


def write_secret(path, text):
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text)
    os.replace(tmp, path)


def repo_conf():
    return read_json(os.path.join(SDIR, "repo.json"))


def env_for(conf, secret=None, pw_file=None):
    e = dict(os.environ)
    for k in ("RESTIC_PASSWORD", "RESTIC_PASSWORD_COMMAND", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY"):
        e.pop(k, None)
    e["RESTIC_REPOSITORY"] = conf["repo"]
    e["RESTIC_PASSWORD_FILE"] = pw_file or os.path.join(SDIR, "password")
    e["RESTIC_CACHE_DIR"] = os.path.join(ODIR, "cache")
    if conf.get("key"):
        e["AWS_ACCESS_KEY_ID"] = conf["key"]
        e["AWS_SECRET_ACCESS_KEY"] = secret if secret is not None else open(os.path.join(SDIR, "secret")).read().strip()
        e["AWS_DEFAULT_REGION"] = conf.get("region") or "us-east-1"
    return e


def sftp_command(conf):
    """How restic reaches a Storage Box: our own key and known_hosts, never a password prompt."""
    return " ".join([SSH, "-p", conf.get("port") or BOXPORT, "-i", os.path.join(SDIR, BOXKEY), "-o", "IdentitiesOnly=yes",
                     "-o", "UserKnownHostsFile=" + os.path.join(SDIR, "known_hosts"), "-o", "StrictHostKeyChecking=accept-new",
                     "-o", "BatchMode=yes", "-o", "ServerAliveInterval=30", "-o", "ConnectTimeout=20",
                     "%s@%s" % (conf["user"], conf["host"]), "-s", "sftp"])


def rargs(conf, args):
    """restic's command line: a Storage Box adds its sftp.command right after the command name."""
    args = list(args)
    if conf.get("kind") == "storagebox":
        args = args[:1] + ["-o", "sftp.command=" + sftp_command(conf)] + args[1:]
    return [RESTIC] + args


def restic(conf, args, timeout=120, secret=None, pw_file=None, stdout=None):
    return subprocess.run(rargs(conf, args), env=env_for(conf, secret, pw_file), capture_output=stdout is None,
                          stdout=stdout, text=True, timeout=timeout)


def clean_err(text):
    """restic's error, short and without anything secret-looking."""
    t = (text or "").strip().splitlines()
    t = [l for l in t if l.strip() and not l.startswith("{")][-3:]
    msg = " ".join(t)[:300]
    return re.sub(r"(?i)(key|secret|password|token)[=:]\S+", r"\1=(hidden)", msg) or "restic gave no answer"


def have_restic():
    return shutil.which(RESTIC) is not None or os.path.isfile(RESTIC)


def install_restic():
    if have_restic():
        return None
    r = subprocess.run(["apt-get", "install", "-y", "-q", "restic"], capture_output=True, text=True, timeout=600,
                       env=dict(os.environ, DEBIAN_FRONTEND="noninteractive"))
    if r.returncode != 0 or not have_restic():
        return "could not install restic (apt-get install restic): " + clean_err(r.stderr or r.stdout)
    return None


def state_get():
    return read_json(OSTATE, {}) or {}


def state_set(**kw):
    st = state_get()
    st.update(kw)
    write_json(OSTATE, st)
    return st


# ------------------------------------------------------------------------------------------------- connect
def cmd_setup():
    try:
        req = json.loads(sys.stdin.read() or "{}")
    except ValueError:
        return out({"ok": False, "error": "bad request"})
    endpoint = str(req.get("endpoint", "")).strip().lower()
    endpoint = re.sub(r"^https?://", "", endpoint).strip("/")
    bucket = str(req.get("bucket", "")).strip().lower()
    key, secret, pw = str(req.get("key", "")).strip(), str(req.get("secret", "")).strip(), str(req.get("password", ""))
    local = str(req.get("local", ""))
    if req.get("kind") == "storagebox":
        conf = box_conf(req)
        if isinstance(conf, str):
            return out({"ok": False, "error": conf})
        if len(pw) < 12:
            return out({"ok": False, "error": "Choose a backup password of at least 12 characters (keep it in your password manager)."})
        err = install_restic() or box_key(conf, str(req.get("box_password", "")))
        if err:
            return out({"ok": False, "error": err})
        secret = ""
    elif local:       # a folder on the server instead of a bucket: only for tests (OFFSITE_ALLOW_LOCAL=1)
        if os.environ.get("OFFSITE_ALLOW_LOCAL") != "1" or not local.startswith("/"):
            return out({"ok": False, "error": "a folder can't be used as off-site storage"})
        conf = {"repo": local, "endpoint": "", "bucket": "", "key": ""}
    else:
        if not ENDPOINT.match(endpoint):
            return out({"ok": False, "error": "The endpoint looks wrong. For Hetzner it is like fsn1.your-objectstorage.com."})
        if not BUCKET.match(bucket):
            return out({"ok": False, "error": "The bucket name looks wrong (3-63 small letters, digits, dots or dashes)."})
        if not key or not secret:
            return out({"ok": False, "error": "Both the access key and the secret key are needed."})
        conf = {"repo": "s3:https://%s/%s/harrbor" % (endpoint, bucket), "endpoint": endpoint, "bucket": bucket, "key": key,
                "region": (endpoint.split(".")[0] if endpoint.endswith("your-objectstorage.com") else "us-east-1")}
    if len(pw) < 12:
        return out({"ok": False, "error": "Choose a password of at least 12 characters (keep it in your password manager)."})
    err = install_restic()
    if err:
        return out({"ok": False, "error": err})
    return connect(conf, secret, pw)


def box_conf(req):
    host = re.sub(r"^(sftp|ssh)://", "", str(req.get("host", "")).strip().lower()).strip("/")
    if "@" in host:
        user, host = host.split("@", 1)
    else:
        user = ""
    user = str(req.get("user", "")).strip().lower() or user or host.split(".")[0]
    if not BOXHOST.match(host):
        return "The server address looks wrong. It is on the Storage Box's page, like u123456.your-storagebox.de."
    if not BOXUSER.match(user):
        return "The username looks wrong. It is on the Storage Box's page, like u123456."
    return {"kind": "storagebox", "repo": "sftp:%s@%s:harrbor" % (user, host), "host": host, "user": user, "port": BOXPORT,
            "endpoint": host, "bucket": "", "key": ""}


def box_key(conf, box_pw):
    """Make the server's own SSH key (once) and put it on the box with the box password, unless the key works already.
    The password goes to ssh through SSH_ASKPASS from the environment: it is never on a command line or in a file."""
    os.makedirs(SDIR, mode=0o700, exist_ok=True)
    key = os.path.join(SDIR, BOXKEY)
    try:
        if not os.path.exists(key):
            r = subprocess.run([KEYGEN, "-q", "-t", "ed25519", "-N", "", "-C", "harrbor-backup", "-f", key],
                               capture_output=True, text=True, timeout=60)
            if r.returncode != 0 or not os.path.exists(key + ".pub"):
                return "Could not make the server's SSH key: " + clean_err(r.stderr)
        os.chmod(key, 0o600)
        base = [SSH, "-p", conf["port"], "-o", "UserKnownHostsFile=" + os.path.join(SDIR, "known_hosts"),
                "-o", "StrictHostKeyChecking=accept-new", "-o", "ConnectTimeout=20"]
        who = "%s@%s" % (conf["user"], conf["host"])
        r = subprocess.run(base + ["-i", key, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", who, "ls"],
                           capture_output=True, text=True, timeout=60, stdin=subprocess.DEVNULL)
        if r.returncode != 255:                               # ssh itself got in (255 = ssh's own failure)
            return None                                       # the key is on the box already (connecting again)
        if not box_pw:
            return "Type the Storage Box's password (used once, to put this server's key on the box; it isn't saved)."
        ask = os.path.join(SDIR, ".askpass")
        write_secret(ask, '#!/bin/sh\nprintf "%s\\n" "$HARRBOR_BOX_PW"\n')
        os.chmod(ask, 0o700)
        env = dict(os.environ, HARRBOR_BOX_PW=box_pw, SSH_ASKPASS=ask, SSH_ASKPASS_REQUIRE="force", DISPLAY=":0")
        try:
            r = subprocess.run(base + ["-o", "PubkeyAuthentication=no", "-o", "PreferredAuthentications=password,keyboard-interactive",
                                       "-o", "NumberOfPasswordPrompts=1", who, "install-ssh-key"],
                               input=open(key + ".pub").read(), capture_output=True, text=True, timeout=90, env=env,
                               start_new_session=True)
        finally:
            os.remove(ask)
        low = (r.stderr or "").lower()
        if r.returncode != 0:
            if "permission denied" in low:
                return "The Storage Box refused that username or password."
            if "could not resolve" in low or "timed out" in low or "refused" in low or "no route" in low:
                return ("Could not reach the Storage Box. Check the server address, and that SSH support and External "
                        "reachability are on in its settings.")
            return "Could not put the key on the Storage Box: " + clean_err(r.stderr)
        r = subprocess.run(base + ["-i", key, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", who, "ls"],
                           capture_output=True, text=True, timeout=60, stdin=subprocess.DEVNULL)
        if r.returncode == 255:
            return "The key was sent, but the Storage Box still refuses it: " + clean_err(r.stderr)
        return None
    except (OSError, subprocess.SubprocessError) as e:
        return "Could not reach the Storage Box: %s" % e


def connect(conf, secret, pw):
    os.makedirs(SDIR, mode=0o700, exist_ok=True)
    tmp_pw = os.path.join(SDIR, ".password-try")
    write_secret(tmp_pw, pw)
    try:
        r = restic(conf, ["cat", "config", "--no-lock"], timeout=60, secret=secret, pw_file=tmp_pw)
        made = False
        if r.returncode != 0:
            low = (r.stderr or "").lower()
            if "wrong password" in low or "no key found" in low:
                return out({"ok": False, "error": "That %s already holds Harrbor backups, made with another password. "
                                                  "Type the password you chose then (or use a new %s)." % ((where(conf),) * 2)})
            if not ("does not exist" in low or "is there a repository" in low or "no such file" in low) or "access denied" in low or "forbidden" in low:
                return out({"ok": False, "error": "Could not reach the %s: %s" % (where(conf), clean_err(r.stderr))})
            r = restic(conf, ["init"], timeout=120, secret=secret, pw_file=tmp_pw)
            if r.returncode != 0:
                return out({"ok": False, "error": "Could not set up the %s: %s" % (where(conf), clean_err(r.stderr))})
            made = True
        if secret:
            write_secret(os.path.join(SDIR, "secret"), secret)
        os.replace(tmp_pw, os.path.join(SDIR, "password"))
        conf["connected"] = now()
        write_json(os.path.join(SDIR, "repo.json"), conf, 0o600)
        cron(True)
        state_set(error="", connected=now())
        return out({"ok": True, "new": made})
    finally:
        if os.path.exists(tmp_pw):
            os.remove(tmp_pw)


def where(conf):
    return "Storage Box" if conf.get("kind") == "storagebox" else "bucket"


def cmd_forget():
    for n in ("repo.json", "secret", "password"):
        p = os.path.join(SDIR, n)
        if os.path.exists(p):
            os.remove(p)
    cron(False)
    st = state_get()
    write_json(OSTATE, {"forgotten": now(), "last_ok": st.get("last_ok", "")})
    out({"ok": True})


def cron(on):
    if os.environ.get("OFFSITE_NO_CRON") == "1":
        return
    try:
        if on:
            me = os.path.abspath(__file__)
            with open(CRON + ".tmp", "w") as f:
                f.write("# Harrbor off-site backup (lib/offsite.py), every night\nSHELL=/bin/sh\n"
                        "17 3 * * * root /usr/bin/python3 %s run nightly >/dev/null 2>&1\n" % me)
            os.replace(CRON + ".tmp", CRON)
        elif os.path.exists(CRON):
            os.remove(CRON)
    except OSError:
        pass


# ------------------------------------------------------------------------------------------------- back up
def dump_databases(log):
    """One consistent dump per database container; their raw folders are left out of the version."""
    os.makedirs(DUMPS, mode=0o700, exist_ok=True)
    skip, made = [], []
    try:
        ps = subprocess.run([DOCKER, "ps", "--format", "{{.Names}}\t{{.Image}}"], capture_output=True, text=True, timeout=30).stdout
    except (OSError, subprocess.SubprocessError):
        ps = ""
    for line in ps.splitlines():
        name, _, image = line.partition("\t")
        img = image.lower().split("@")[0]
        kind = "postgres" if re.search(r"(^|/)(postgres|postgis)|immich-app/postgres|pgvecto", img) else \
               "mysql" if re.search(r"(^|/)(mariadb|mysql)(:|$)", img) else None
        if not kind or not re.match(r"^[A-Za-z0-9_.-]+$", name):
            continue
        if kind == "postgres":
            sh = 'pg_dumpall -U "${POSTGRES_USER:-postgres}"'
        else:
            sh = ('if command -v mariadb-dump >/dev/null; then D=mariadb-dump; else D=mysqldump; fi; '
                  '$D -uroot -p"${MYSQL_ROOT_PASSWORD:-$MARIADB_ROOT_PASSWORD}" --single-transaction --quick --all-databases')
        dst = os.path.join(DUMPS, name + ".sql.gz")
        try:
            with open(dst + ".tmp", "wb") as f:
                p1 = subprocess.Popen([DOCKER, "exec", name, "sh", "-c", sh], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
                p2 = subprocess.Popen(["gzip", "-c"], stdin=p1.stdout, stdout=f)
                p1.stdout.close()
                _, err = p1.communicate(timeout=3600)
                p2.wait(timeout=600)
            if p1.returncode != 0 or os.path.getsize(dst + ".tmp") < 30:
                log("database %s: dump failed (%s); its raw folder is backed up instead" % (name, clean_err(err.decode("utf-8", "replace"))))
                os.remove(dst + ".tmp")
                continue
            os.replace(dst + ".tmp", dst)
            made.append(name)
            # the database's own folder (raw files, inconsistent while running): left out, the dump has it
            mounts = subprocess.run([DOCKER, "inspect", "-f", "{{range .Mounts}}{{.Source}}\t{{.Destination}}\n{{end}}", name],
                                    capture_output=True, text=True, timeout=30).stdout
            for m in mounts.splitlines():
                src, _, dest = m.partition("\t")
                if dest in ("/var/lib/postgresql/data", "/var/lib/mysql") and src.startswith(DATA + "/"):
                    skip.append(src)
        except (OSError, subprocess.SubprocessError) as e:
            log("database %s: dump failed (%s)" % (name, e))
            try:
                os.remove(dst + ".tmp")
            except OSError:
                pass
    # databases no longer running: their old dumps go
    for n in os.listdir(DUMPS):
        if n.endswith(".sql.gz") and n[:-7] not in made:
            os.remove(os.path.join(DUMPS, n))
    return made, skip


def _backup_sqlite(src_path, dst_path, label, log):
    if not os.path.exists(src_path):
        return
    try:
        src = sqlite3.connect("file:%s?mode=ro" % src_path, uri=True, timeout=30)
        out_db = sqlite3.connect(dst_path + ".tmp")
        src.backup(out_db)
        out_db.close(); src.close()
        os.replace(dst_path + ".tmp", dst_path)
    except sqlite3.Error as e:
        log("%s database: %s" % (label, e))


def umbrel_settings(log):
    """Umbrel's settings (umbrel.yaml) and databases, copied consistently."""
    dst = os.path.join(ODIR, "umbrel")
    os.makedirs(dst, mode=0o700, exist_ok=True)
    try:
        shutil.copy2(os.path.join(DATA, "umbrel.yaml"), os.path.join(dst, "umbrel.yaml"))
    except OSError:
        pass
    _backup_sqlite(os.path.join(DATA, "umbrel.db"), os.path.join(dst, "umbrel.db"), "Umbrel's", log)
    os.makedirs(DUMPS, mode=0o700, exist_ok=True)
    _backup_sqlite(os.path.join(STATE, "portfolio", "portfolio.db"), os.path.join(DUMPS, "portfolio.db"), "Portfolio", log)
    wf_profiles = os.path.join(DATA, "app-data", "wealthfolio", "data", "profiles")
    if os.path.isdir(wf_profiles):
        for prof in sorted(os.listdir(wf_profiles)):
            wf_db = os.path.join(wf_profiles, prof, "app.db")
            if re.match(r"^[A-Za-z0-9_-]+$", prof) and os.path.isfile(wf_db):
                _backup_sqlite(wf_db, os.path.join(DUMPS, "wealthfolio-%s.db" % prof), "Wealthfolio(%s)" % prof, log)


def cmd_run(reason="by hand"):
    conf = repo_conf()
    if not conf:
        return out({"ok": False, "error": "not connected"})
    os.makedirs(ODIR, mode=0o700, exist_ok=True)
    lk = open(LOCKF, "a+")
    try:
        fcntl.flock(lk, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return out({"ok": False, "error": "a backup is already running"})
    lines = []
    def log(s):
        lines.append(time.strftime("%H:%M:%S ") + s)
        with open(LOG, "w") as f:
            f.write("\n".join(lines) + "\n")
    t0 = time.time()
    state_set(running=now(), reason=reason, error="")
    write_json(PROGRESS, {"step": "databases", "percent": 0})
    log("backup started (%s)" % reason)
    try:
        made, skip = dump_databases(log)
        log("databases dumped: %s" % (", ".join(made) or "none found"))
        umbrel_settings(log)
        write_json(PROGRESS, {"step": "upload", "percent": 0})
        paths = [p for _, p in PARTS if os.path.exists(p)]
        args = ["backup", "--json", "--tag", "harrbor", "--host", "harrbor", "--one-file-system"]
        for e in EXCLUDE + skip:
            args += ["--exclude", e]
        args += paths
        p = subprocess.Popen(rargs(conf, args), env=env_for(conf), stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        summary, last = None, 0
        for line in p.stdout:
            try:
                j = json.loads(line)
            except ValueError:
                continue
            if j.get("message_type") == "status" and time.time() - last > 2:
                last = time.time()
                write_json(PROGRESS, {"step": "upload", "percent": round(100 * (j.get("percent_done") or 0), 1),
                                      "files": j.get("files_done", 0), "bytes": j.get("bytes_done", 0), "total": j.get("total_bytes", 0)})
            elif j.get("message_type") == "summary":
                summary = j
        err = p.stderr.read()
        p.wait()
        if p.returncode not in (0, 3) or not summary:      # 3 = some files could not be read (still a version)
            raise RuntimeError("backup failed: " + clean_err(err))
        if p.returncode == 3:
            log("some files could not be read: " + clean_err(err))
        log("version %s saved: %d files, %s new" % (summary.get("snapshot_id", "")[:8], summary.get("total_files_processed", 0),
                                                    human(summary.get("data_added", 0))))
        write_json(PROGRESS, {"step": "tidy", "percent": 100})
        prune = time.gmtime().tm_wday == 6 or reason == "prune"
        r = restic(conf, ["forget", "--tag", "harrbor"] + KEEP + (["--prune"] if prune else []), timeout=7200)
        if r.returncode != 0:
            log("tidying old versions failed: " + clean_err(r.stderr))
        if time.gmtime().tm_mday == 1 or reason == "check":      # monthly: read back part of the data
            r = restic(conf, ["check", "--read-data-subset=2%"], timeout=7200)
            state_set(checked=now(), check_ok=r.returncode == 0)
            log("monthly check: " + ("passed" if r.returncode == 0 else "FAILED " + clean_err(r.stderr)))
        runs = state_get().get("runs") or {}
        runs[summary.get("snapshot_id", "")[:8]] = {"files": summary.get("total_files_processed", 0), "added": summary.get("data_added", 0)}
        if len(runs) > 60:
            runs = dict(list(runs.items())[-60:])   # the newest 60 runs
        state_set(running="", last_ok=now(), last_added=summary.get("data_added", 0), last_files=summary.get("total_files_processed", 0),
                  last_secs=int(time.time() - t0), error="", runs=runs)
        cache_versions(conf)
        out({"ok": True, "snapshot": summary.get("snapshot_id", "")[:8]})
    except Exception as e:      # the run must never leave "running" behind
        log(str(e))
        state_set(running="", last_fail=now(), error=str(e)[:300])
        out({"ok": False, "error": str(e)[:300]})
    finally:
        try:
            os.remove(PROGRESS)
        except OSError:
            pass


def human(n):
    n = float(n or 0)
    for u in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or u == "TB":
            return ("%d %s" if u == "B" else "%.1f %s") % (n, u)
        n /= 1024


# ------------------------------------------------------------------------------------------------- versions
def cache_versions(conf):
    r = restic(conf, ["snapshots", "--json", "--tag", "harrbor", "--no-lock"], timeout=120)
    if r.returncode != 0:
        return None, clean_err(r.stderr)
    try:
        snaps = json.loads(r.stdout or "[]") or []
    except ValueError:
        return None, "unreadable list"
    runs = state_get().get("runs") or {}     # restic before 0.17 keeps no numbers with a version: our own, per run
    vs = []
    for s in snaps:
        sid = s.get("short_id") or s.get("id", "")[:8]
        sm = s.get("summary") or runs.get(sid) or {}
        vs.append({"id": sid, "time": utc(s.get("time", "")), "files": sm.get("total_files_processed", sm.get("files")),
                   "added": sm.get("data_added", sm.get("added"))})
    vs.sort(key=lambda v: v["time"], reverse=True)
    size = None
    r = restic(conf, ["stats", "--json", "--mode", "raw-data", "--no-lock"], timeout=300)
    if r.returncode == 0:
        try:
            size = json.loads(r.stdout).get("total_size")
        except ValueError:
            pass
    state_set(versions=vs, versions_at=now(), size=size if size is not None else state_get().get("size"))
    return vs, None


def utc(t):
    """restic's time ("2026-12-07T06:38:14.123456789+01:00" or "...Z") as UTC "2026-12-07T05:38:14Z"."""
    m = re.match(r"^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(?:\.\d+)?(Z|[+-]\d\d:?\d\d)?$", t or "")
    if not m:
        return (t or "")[:19] + "Z"
    import calendar
    secs = calendar.timegm(time.strptime(m.group(1), "%Y-%m-%dT%H:%M:%S"))
    off = m.group(2) or "Z"
    if off != "Z":
        sign = -1 if off[0] == "-" else 1
        hh, mm = int(off[1:3]), int(off[-2:])
        secs -= sign * (hh * 3600 + mm * 60)
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(secs))


def cmd_versions():
    conf = repo_conf()
    if not conf:
        return out({"ok": False, "error": "not connected"})
    vs, err = cache_versions(conf)
    out({"ok": vs is not None, "versions": vs or [], "error": err or ""})


def cmd_restore_files(vid, folders):
    """Copy folders out of a version into Files > Home > Restored from backup/<date>: nothing on the server is
    overwritten, you move what you need back yourself."""
    conf = repo_conf()
    if not conf:
        return out({"ok": False, "error": "not connected"})
    if not re.match(r"^[0-9a-f]{8,64}$", vid or ""):
        return out({"ok": False, "error": "bad version"})
    allowed = {name: path for name, path in PARTS if name != "Secrets"}
    inc = []
    for f in folders:
        part, _, rest = f.partition("/")
        if part not in allowed or ".." in rest.split("/"):
            return out({"ok": False, "error": "can't restore %s" % f})
        inc.append(os.path.join(allowed[part], rest).rstrip("/"))
    vs = {v["id"]: v for v in (state_get().get("versions") or [])}
    try:        # the folder is named after the version's time, in the server's own time
        import calendar
        t = calendar.timegm(time.strptime(vs.get(vid[:8], {}).get("time") or now(), "%Y-%m-%dT%H:%M:%SZ"))
    except ValueError:
        t = time.time()
    target = os.path.join(HOME, RESTORED, time.strftime("%Y-%m-%d %H-%M", time.localtime(t)))
    tmp = os.path.join(HOME, RESTORED, ".restoring-%d" % os.getpid())
    os.makedirs(tmp, exist_ok=True)
    args = ["restore", vid, "--target", tmp]
    for p in inc:
        args += ["--include", p]
    r = restic(conf, args, timeout=6 * 3600)
    if r.returncode != 0:
        shutil.rmtree(tmp, ignore_errors=True)
        return out({"ok": False, "error": "restore failed: " + clean_err(r.stderr)})
    # restic puts each folder under its full path on the server: move it to <part>/<folder> (Files/Photos...)
    for f, p in zip(folders, inc):
        src, dst = tmp + p, os.path.join(target, f.rstrip("/"))
        if not os.path.exists(src):
            continue
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if os.path.exists(dst):
            shutil.rmtree(dst) if os.path.isdir(dst) and not os.path.islink(dst) else os.remove(dst)
        shutil.move(src, dst)
    shutil.rmtree(tmp, ignore_errors=True)
    try:        # Files shows them as yours (Umbrel's files belong to its user, 1000)
        st = os.stat(HOME)
        for root, dirs, files in os.walk(os.path.join(HOME, RESTORED)):
            for n in dirs + files:
                try:
                    os.lchown(os.path.join(root, n), st.st_uid, st.st_gid)
                except OSError:
                    pass
        os.chown(os.path.join(HOME, RESTORED), st.st_uid, st.st_gid)
    except OSError:
        pass
    out({"ok": True, "folder": os.path.relpath(target, HOME)})


# ------------------------------------------------------------------------------------------------- state
def cmd_state():
    conf = repo_conf()
    st = state_get()
    running = bool(st.get("running"))
    if running:         # a run that died without saying so (the server restarted)
        lk = open(LOCKF, "a+") if os.path.isdir(ODIR) else None
        try:
            if lk:
                fcntl.flock(lk, fcntl.LOCK_EX | fcntl.LOCK_NB)
                fcntl.flock(lk, fcntl.LOCK_UN)
                running = False
                st = state_set(running="", error=st.get("error") or "the last backup stopped half way (server restarted?)")
        except OSError:
            pass
    res = {"connected": bool(conf), "restic": have_restic(), "running": running, "progress": read_json(PROGRESS) if running else None,
           "last_ok": st.get("last_ok", ""), "last_fail": st.get("last_fail", ""), "error": st.get("error", ""),
           "last_added": st.get("last_added"), "last_files": st.get("last_files"), "last_secs": st.get("last_secs"),
           "versions": st.get("versions") or [], "versions_at": st.get("versions_at", ""), "size": st.get("size"),
           "checked": st.get("checked", ""), "check_ok": st.get("check_ok"), "nightly": os.path.exists(CRON),
           "parts": [n for n, _ in PARTS if n != "Secrets"], "keep": "7 daily, 4 weekly, 6 monthly"}
    if conf:
        kind = conf.get("kind") or ("s3" if conf.get("key") else "local")
        res.update(endpoint=conf.get("endpoint", ""), bucket=conf.get("bucket", ""), connected_at=conf.get("connected", ""),
                   kind=kind, local=kind == "local", host=conf.get("host", ""), user=conf.get("user", ""))
    try:
        with open(LOG) as f:
            res["log"] = f.read()[-2000:]
    except OSError:
        res["log"] = ""
    out(res)


def out(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()
    return obj


def main(argv):
    cmd = argv[1] if len(argv) > 1 else "state"
    if cmd == "state":
        return cmd_state()
    if cmd == "setup":
        return cmd_setup()
    if cmd == "run":
        return cmd_run(argv[2] if len(argv) > 2 else "by hand")
    if cmd == "kick":
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "run"] + argv[2:3], stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return out({"ok": True})
    if cmd == "versions":
        return cmd_versions()
    if cmd == "restore-files":
        return cmd_restore_files(argv[2] if len(argv) > 2 else "", argv[3:])
    if cmd == "forget":
        return cmd_forget()
    sys.stderr.write(__doc__)
    return 2


if __name__ == "__main__":
    r = main(sys.argv)
    sys.exit(r if isinstance(r, int) else 0)
