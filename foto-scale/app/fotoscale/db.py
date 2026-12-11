"""Jobs, kept in SQLite (<data>/jobs.db)."""

import json
import os
import secrets
import sqlite3
import threading
import time

# the order a job moves through; "send" jobs go queued -> finished
STATES = ["queued", "downloaded", "downscaled", "upscaling", "upscaled", "finished", "failed"]
ACTIVE = ["queued", "downloaded", "downscaled", "upscaling", "upscaled"]

UPSCALE_STATES = ["pending", "claimed", "upscaling", "compressing", "uploading", "done", "failed"]
UPSCALE_ACTIVE = ("pending", "claimed", "upscaling", "compressing", "uploading")
UPSCALE_LEASE_SECONDS = 900

COLUMNS = {
    "mode": "TEXT", "album_id": "TEXT", "album_name": "TEXT", "source_url": "TEXT", "page_url": "TEXT",
    "filename": "TEXT", "state": "TEXT", "note": "TEXT", "error": "TEXT", "attempts": "INTEGER DEFAULT 0",
    "next_try": "REAL DEFAULT 0", "orig_asset": "TEXT", "final_asset": "TEXT", "width": "INTEGER",
    "height": "INTEGER", "factor": "INTEGER", "tw": "INTEGER", "th": "INTEGER", "skip_topaz": "INTEGER DEFAULT 0",
    "topaz_run": "TEXT", "fmt": "TEXT", "alpha": "INTEGER DEFAULT 0", "taken": "TEXT", "created": "REAL",
    "updated": "REAL", "finished": "REAL", "model": "TEXT",
}

UPSCALE_COLUMNS = {
    "immich_asset_id", "original_filename", "model", "scale", "status",
    "worker_id", "lease_until", "attempts", "error", "upscaled_asset_id",
    "stack_id", "created_at", "updated_at",
}


class Jobs:
    def __init__(self, data_dir):
        self.path = os.path.join(data_dir, "jobs.db")
        self.lock = threading.RLock()
        self.conn = sqlite3.connect(self.path, check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        with self.lock:
            self.conn.execute("CREATE TABLE IF NOT EXISTS jobs (id INTEGER PRIMARY KEY AUTOINCREMENT)")
            have = {r[1] for r in self.conn.execute("PRAGMA table_info(jobs)")}
            for col, typ in COLUMNS.items():          # new columns are added in place, old data is kept
                if col not in have:
                    self.conn.execute("ALTER TABLE jobs ADD COLUMN %s %s" % (col, typ))
            self.conn.execute("CREATE TABLE IF NOT EXISTS events (id INTEGER PRIMARY KEY AUTOINCREMENT, "
                              "job INTEGER, at REAL, text TEXT)")
            self.conn.execute(
                """CREATE TABLE IF NOT EXISTS upscale_jobs (
                    id TEXT PRIMARY KEY,
                    immich_asset_id TEXT NOT NULL,
                    original_filename TEXT,
                    model TEXT NOT NULL,
                    scale TEXT NOT NULL,
                    status TEXT NOT NULL,
                    worker_id TEXT,
                    lease_until REAL,
                    attempts INTEGER DEFAULT 0,
                    error TEXT,
                    upscaled_asset_id TEXT,
                    stack_id TEXT,
                    created_at REAL,
                    updated_at REAL
                )"""
            )
            self.conn.execute("CREATE INDEX IF NOT EXISTS idx_upscale_asset ON upscale_jobs (immich_asset_id)")
            self.conn.execute("CREATE INDEX IF NOT EXISTS idx_upscale_status ON upscale_jobs (status, created_at)")
            self.conn.execute(
                """CREATE TABLE IF NOT EXISTS workers (
                    worker_id TEXT PRIMARY KEY,
                    hostname TEXT,
                    mode TEXT,
                    active_jobs INTEGER DEFAULT 0,
                    last_seen REAL
                )"""
            )
            self.conn.commit()

    def add(self, **f):
        f = {k: v for k, v in f.items() if k in COLUMNS}
        now = time.time()
        f.setdefault("state", "queued")
        f["created"] = f["updated"] = now
        with self.lock:
            cur = self.conn.execute("INSERT INTO jobs (%s) VALUES (%s)" % (",".join(f), ",".join("?" * len(f))),
                                    list(f.values()))
            self.conn.commit()
            jid = cur.lastrowid
        self.event(jid, "Added (%s)" % f.get("mode", "?"))
        return jid

    def get(self, jid):
        with self.lock:
            r = self.conn.execute("SELECT * FROM jobs WHERE id=?", (jid,)).fetchone()
        return dict(r) if r else None

    def update(self, jid, **f):
        f = {k: v for k, v in f.items() if k in COLUMNS}
        if not f:
            return
        f["updated"] = time.time()
        with self.lock:
            self.conn.execute("UPDATE jobs SET %s WHERE id=?" % ",".join("%s=?" % k for k in f), list(f.values()) + [jid])
            self.conn.commit()

    def delete(self, jid):
        with self.lock:
            self.conn.execute("DELETE FROM jobs WHERE id=?", (jid,))
            self.conn.execute("DELETE FROM events WHERE job=?", (jid,))
            self.conn.commit()

    def list(self, limit=100, states=None):
        q, args = "SELECT * FROM jobs", []
        if states:
            q += " WHERE state IN (%s)" % ",".join("?" * len(states))
            args += list(states)
        q += " ORDER BY id DESC LIMIT ?"
        with self.lock:
            return [dict(r) for r in self.conn.execute(q, args + [limit])]

    def ready(self, state, now=None):
        """Jobs in `state` whose retry wait is over, oldest first."""
        with self.lock:
            return [dict(r) for r in self.conn.execute(
                "SELECT * FROM jobs WHERE state=? AND next_try<=? ORDER BY id", (state, now or time.time()))]

    def count(self, state):
        with self.lock:
            return self.conn.execute("SELECT COUNT(*) FROM jobs WHERE state=?", (state,)).fetchone()[0]

    def counts(self):
        with self.lock:
            rows = self.conn.execute("SELECT state, COUNT(*) FROM jobs GROUP BY state").fetchall()
        out = {s: 0 for s in STATES}
        out.update({r[0]: r[1] for r in rows})
        return out

    def event(self, jid, text):
        with self.lock:
            self.conn.execute("INSERT INTO events (job, at, text) VALUES (?,?,?)", (jid, time.time(), str(text)[:500]))
            self.conn.commit()

    def events(self, jid, limit=50):
        with self.lock:
            return [dict(r) for r in self.conn.execute(
                "SELECT at, text FROM events WHERE job=? ORDER BY id DESC LIMIT ?", (jid, limit))]

    # -- Gigapixel cloud upscale queue & PC workers
    def enqueue_upscale(self, asset_id, original_filename, model, scale):
        now = time.time()
        with self.lock:
            existing = self.conn.execute(
                "SELECT * FROM upscale_jobs WHERE immich_asset_id=? AND status IN (%s) "
                "ORDER BY created_at DESC LIMIT 1" % ",".join("?" * len(UPSCALE_ACTIVE)),
                [asset_id] + list(UPSCALE_ACTIVE),
            ).fetchone()
            if existing:
                return dict(existing), False
            jid = "up_%s" % secrets.token_hex(6)
            self.conn.execute(
                """INSERT INTO upscale_jobs
                   (id, immich_asset_id, original_filename, model, scale, status,
                    worker_id, lease_until, attempts, error, upscaled_asset_id, stack_id, created_at, updated_at)
                   VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                (jid, asset_id, original_filename or "", model, scale, "pending",
                 None, 0.0, 0, "", None, None, now, now),
            )
            self.conn.commit()
            row = self.conn.execute("SELECT * FROM upscale_jobs WHERE id=?", (jid,)).fetchone()
            return dict(row), True


    def enqueue_compress(self, asset_id, original_filename, quality=90):
        now = time.time()
        quality = max(50, min(100, int(quality)))
        with self.lock:
            existing = self.conn.execute(
                "SELECT * FROM upscale_jobs WHERE immich_asset_id=? AND status IN (%s) "
                "ORDER BY created_at DESC LIMIT 1" % ",".join("?" * len(UPSCALE_ACTIVE)),
                [asset_id] + list(UPSCALE_ACTIVE),
            ).fetchone()
            if existing:
                return dict(existing), False
            jid = "cmp_%s" % secrets.token_hex(6)
            self.conn.execute(
                """INSERT INTO upscale_jobs
                   (id, immich_asset_id, original_filename, model, scale, status,
                    worker_id, lease_until, attempts, error, upscaled_asset_id, stack_id, created_at, updated_at)
                   VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
                (jid, asset_id, original_filename or "", "WebP Compress", "q%d" % quality, "compressing",
                 "server", 0.0, 0, "", None, None, now, now),
            )
            self.conn.commit()
            row = self.conn.execute("SELECT * FROM upscale_jobs WHERE id=?", (jid,)).fetchone()
            return dict(row), True

    def get_upscale(self, jid):
        with self.lock:
            r = self.conn.execute("SELECT * FROM upscale_jobs WHERE id=?", (jid,)).fetchone()
        return dict(r) if r else None

    def list_upscale(self, limit=50, asset_ids=None):
        q = "SELECT * FROM upscale_jobs"
        args = []
        if asset_ids:
            q += " WHERE immich_asset_id IN (%s)" % ",".join("?" * len(asset_ids))
            args += list(asset_ids)
        q += " ORDER BY created_at DESC LIMIT ?"
        args.append(int(limit))
        with self.lock:
            return [dict(r) for r in self.conn.execute(q, args)]

    def update_upscale(self, jid, **fields):
        f = {k: v for k, v in fields.items() if k in UPSCALE_COLUMNS}
        if not f:
            return None
        f["updated_at"] = time.time()
        with self.lock:
            self.conn.execute(
                "UPDATE upscale_jobs SET %s WHERE id=?" % ",".join("%s=?" % k for k in f),
                list(f.values()) + [jid],
            )
            self.conn.commit()
            r = self.conn.execute("SELECT * FROM upscale_jobs WHERE id=?", (jid,)).fetchone()
        return dict(r) if r else None

    def delete_upscale(self, jid):
        with self.lock:
            r = self.conn.execute("SELECT status FROM upscale_jobs WHERE id=?", (jid,)).fetchone()
            if not r:
                return None
            if r["status"] not in ("pending", "failed"):
                return False
            self.conn.execute("DELETE FROM upscale_jobs WHERE id=?", (jid,))
            self.conn.commit()
        return True

    def retry_upscale(self, jid):
        now = time.time()
        with self.lock:
            r = self.conn.execute("SELECT * FROM upscale_jobs WHERE id=?", (jid,)).fetchone()
            if not r:
                return None
            self.conn.execute(
                "UPDATE upscale_jobs SET status='pending', worker_id=NULL, lease_until=0, "
                "attempts=0, error='', updated_at=? WHERE id=?",
                (now, jid),
            )
            self.conn.commit()
            r = self.conn.execute("SELECT * FROM upscale_jobs WHERE id=?", (jid,)).fetchone()
        return dict(r) if r else None

    def claim_upscale(self, worker_id, limit=2, lease_seconds=UPSCALE_LEASE_SECONDS, now=None):
        now = time.time() if now is None else float(now)
        limit = max(1, min(10, int(limit or 2)))
        lease_until = now + float(lease_seconds)
        with self.lock:
            self.conn.execute(
                "UPDATE upscale_jobs SET status='pending', worker_id=NULL, lease_until=0, updated_at=? "
                "WHERE status IN ('claimed','upscaling','uploading') AND lease_until > 0 AND lease_until < ?",
                (now, now),
            )
            rows = self.conn.execute(
                "SELECT id FROM upscale_jobs WHERE status='pending' AND model != 'WebP Compress' ORDER BY created_at ASC LIMIT ?",
                (limit,),
            ).fetchall()
            ids = [r["id"] for r in rows]
            out = []
            if ids:
                ph = ",".join("?" * len(ids))
                self.conn.execute(
                    "UPDATE upscale_jobs SET status='claimed', worker_id=?, lease_until=?, "
                    "attempts=COALESCE(attempts,0)+1, updated_at=? WHERE id IN (%s)" % ph,
                    [worker_id, lease_until, now] + ids,
                )
                out = [dict(r) for r in self.conn.execute(
                    "SELECT * FROM upscale_jobs WHERE id IN (%s) ORDER BY created_at ASC" % ph,
                    ids,
                ).fetchall()]
            self.conn.commit()
            return out

    def heartbeat_worker(self, worker_id, hostname="", mode="auto", active_jobs=0, now=None):
        now = time.time() if now is None else float(now)
        with self.lock:
            self.conn.execute(
                """INSERT INTO workers (worker_id, hostname, mode, active_jobs, last_seen)
                   VALUES (?,?,?,?,?)
                   ON CONFLICT(worker_id) DO UPDATE SET
                     hostname=excluded.hostname,
                     mode=excluded.mode,
                     active_jobs=excluded.active_jobs,
                     last_seen=excluded.last_seen""",
                (str(worker_id)[:120], str(hostname or "")[:120], str(mode or "auto")[:40],
                 int(active_jobs or 0), now),
            )
            self.conn.commit()

    def pending_upscale_count(self):
        with self.lock:
            row = self.conn.execute(
                "SELECT COUNT(*) FROM upscale_jobs WHERE status='pending' AND model != 'WebP Compress'"
            ).fetchone()
        return int(row[0] if row else 0)

    def worker_status(self, stale_seconds=60.0, now=None):
        now = time.time() if now is None else float(now)
        with self.lock:
            rows = [dict(r) for r in self.conn.execute(
                "SELECT worker_id, hostname, mode, active_jobs, last_seen FROM workers ORDER BY last_seen DESC"
            ).fetchall()]
        last_seen = rows[0]["last_seen"] if rows else None
        online = bool(last_seen and (now - float(last_seen)) <= float(stale_seconds))
        return {"worker_online": online, "worker_last_seen": last_seen, "workers": rows}

    def close(self):
        with self.lock:
            self.conn.close()


def to_json(job):
    return json.loads(json.dumps(job, default=str))
