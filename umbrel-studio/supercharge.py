#!/usr/bin/env python3
"""Supercharge: Umbrel's own AI connection (MCP) and Terminal get root access to the whole server while the owner
has switched Supercharge on with the PIN. ai_console.py keeps the PIN, the timer, the options and the log; the app
router calls this file for two addresses on the dashboard's domain:

  POST /mcp        Umbrel's MCP endpoint. Everything still goes to Umbrel, which checks the agent's token. With the
                   AI agents option chosen, the tool list Umbrel answers gets our server_* tools added and the
                   connection's instructions say whether Supercharge is on. A call to one of our tools is answered
                   here, after Umbrel has accepted the same token (a "ping" sent on the agent's behalf), and only
                   while Supercharge is on.
  GET  /mcp/server/download?path=/abs/file          (kit 2.28) file contents over HTTP, not through tool results:
  POST /mcp/server/upload?path=/abs/file[&mode=755]  same token, Supercharge on; every transfer is in Activity
  WS   /terminal   Umbrel's Terminal (the umbrelOS one, not an app's). With the Terminal option chosen and
                   Supercharge on, the request still goes to Umbrel, which checks its one-time ticket; once Umbrel
                   accepts, the router lets go of Umbrel's shell and the browser gets a root shell on the server
                   instead, closed again when Supercharge ends.
"""
import asyncio
import base64
import gzip
import hashlib
import shutil
import subprocess
import tempfile
import codecs
import fcntl
import json
import os
import pty
import re
import signal
import struct
import sys
import termios
import time
import urllib.parse

import ai_console

VERSION = "2.37.1"
BODY_MAX = 8 * 1024 * 1024
READ_MAX = 256 * 1024          # file contents returned per server_read_file call
TRANSFER_MAX = 4 * 1024 ** 3   # one HTTP upload (kit 2.28)
PATCH_MAX = 8 * 1024 * 1024
WHO = "AI agent (Umbrel MCP)"

OFF_TEXT = ("Supercharge is off, so this tool does nothing. Ask the owner to switch it on in Settings > AI agents "
            "> Supercharge (it needs their PIN), then try again.")

TOOLS = [
    {"name": "server_run",
     "description": "Run a shell command as root on the whole server (Ubuntu host with Docker; umbrelOS runs in the "
                    "container \"umbrel\"). Works only while the owner has Supercharge on. Waits at most %d s; for longer "
                    "work set background and follow it with server_job. Explain what you are about to do, and ask "
                    "before deleting data or doing anything that can't be undone." % ai_console.FG_MAX,
     "inputSchema": {"type": "object", "properties": {
         "command": {"type": "string", "description": "The command, run with bash -lc."},
         "timeout": {"type": "integer", "description": "Seconds to wait (1-%d, default 60)." % ai_console.FG_MAX},
         "cwd": {"type": "string", "description": "Folder to run in (default /root)."},
         "background": {"type": "boolean", "description": "Start it as a background job and return its id at once."}},
         "required": ["command"]}},
    {"name": "server_job",
     "description": "A background job's state (running, done, failed, stopped), exit code and output from byte 'from' "
                    "on (use the returned next value for the following call). Supercharge must be on.",
     "inputSchema": {"type": "object", "properties": {
         "id": {"type": "string"}, "from": {"type": "integer", "description": "Byte offset (default 0)."}},
         "required": ["id"]}},
    {"name": "server_job_stop",
     "description": "Stop a background job. Supercharge must be on.",
     "inputSchema": {"type": "object", "properties": {"id": {"type": "string"}}, "required": ["id"]}},
    {"name": "server_read_file",
     "description": "Read any file on the server as root (full path). Text comes back as text, other files as base64; "
                    "at most 256 KB per call, continue with 'from'. Supercharge must be on.",
     "inputSchema": {"type": "object", "properties": {
         "path": {"type": "string"}, "from": {"type": "integer", "description": "Byte offset (default 0)."}},
         "required": ["path"]}},
    {"name": "server_write_file",
     "description": "Write a file on the server as root (full path; folders are made). Replaces the file, or adds to "
                    "its end with append (send a big file in parts). Answers with the file's size and sha256 to check it. "
                    "For big or binary files prefer the HTTP upload (see server_status). Supercharge must be on.",
     "inputSchema": {"type": "object", "properties": {
         "path": {"type": "string"}, "content": {"type": "string"},
         "encoding": {"type": "string", "enum": ["text", "base64", "gzip+base64"], "description": "How content is sent (default text)."},
         "append": {"type": "boolean", "description": "Add to the end of the file instead of replacing it."},
         "mode": {"type": "string", "description": "Octal permissions, e.g. 755 for a script."}},
         "required": ["path", "content"]}},
    {"name": "server_apply_patch",
     "description": "Apply a unified diff (diff -u / git diff) in a folder as root. It is tried first; nothing changes "
                    "unless every part fits. Leaves no .orig or .rej files. Supercharge must be on.",
     "inputSchema": {"type": "object", "properties": {
         "cwd": {"type": "string", "description": "Folder the paths in the diff are relative to."},
         "patch": {"type": "string"},
         "encoding": {"type": "string", "enum": ["text", "base64", "gzip+base64"], "description": "How patch is sent (default text)."},
         "strip": {"type": "integer", "description": "Leading path parts to drop, like patch -p (default 1, for a/ b/)."},
         "check_only": {"type": "boolean", "description": "Only try it; change nothing."}},
         "required": ["cwd", "patch"]}},
    {"name": "server_status",
     "description": "Whether Supercharge (root access through these server_* tools) is on, and until when.",
     "inputSchema": {"type": "object", "properties": {}}},
]
OURS = {t["name"] for t in TOOLS}
GUARDED = {"update_app"}       # kit 2.29: Umbrel's tools that go through the kit's update guard instead
MAINT = os.environ.get("SUPERCHARGE_MAINT", "/opt/server-kit/lib/maintenance.py")


def guarded_update(args):
    """update_app through the kit's guard: restore point, update, health check, version recorded as tested."""
    app = (args or {}).get("appId") or (args or {}).get("app_id") or (args or {}).get("id") or ""
    if not re.match(r"^[a-z0-9-]{1,60}$", str(app)):
        return _result("update_app needs an app id like immich", True)
    if not ai_console.active("mcp"):
        return _result("App updates go through Harrbor's update guard (a restore point first, and a check that the kit was "
                       "tested with the new version). Ask the owner to update %s from the dashboard, or to switch Supercharge "
                       "on so you can start the guarded update." % app, True)
    try:
        p = subprocess.run([sys.executable, MAINT, "guard", app], capture_output=True, text=True, timeout=120)
        g = json.loads(p.stdout or "{}")
    except Exception:
        g = {}
    try:
        p = subprocess.run([sys.executable, MAINT, "start", "app", app], capture_output=True, text=True, timeout=60)
        jid = json.loads(p.stdout or "{}").get("id", "")
    except Exception as e:
        return _result("Could not start the guarded update: %s" % e, True)
    if not jid:
        return _result("Could not start the guarded update: %s" % (p.stdout + p.stderr).strip()[-300:], True)
    ai_console.log(WHO, "update", "%s (guarded, job %s)" % (app, jid))
    note = ""
    if g.get("to") and not g.get("to_tested"):
        note = " Note: %s %s has not been tested with this kit (tested: %s)." % (app, g["to"], g.get("tested_version") or "none")
    return _result("Started a guarded update of %s%s: a restore point first, then Umbrel updates it, and a healthy result is "
                   "recorded as tested. Job %s; follow it with server_run \"python3 %s job %s\" or in Studio > Updates.%s"
                   % (app, (" (%s -> %s)" % (g.get("from") or "?", g.get("to"))) if g.get("to") else "", jid, MAINT, jid, note))


def _left(sec):
    """'2 h 5 min' / '40 min': time left, so nobody has to know the server's clock"""
    m = max(1, int(sec) // 60)
    return ("%d h %d min" % divmod(m, 60)) if m >= 60 else "%d min" % m


def status_text():
    st = ai_console.status()
    if st["on"] and st["opts"].get("mcp"):
        return ("Supercharge is on for %s more: the server_* tools work. Big or binary files go over HTTP with the same "
                "token instead of through tool results: GET <this endpoint>/server/download?path=/abs/file, "
                "POST <this endpoint>/server/upload?path=/abs/file[&mode=755] with the file as the body." % _left(st["left"]))
    return OFF_TEXT


def _result(text, error=False):
    return {"content": [{"type": "text", "text": text}], "isError": bool(error)}


def call_tool(name, args):
    """Answer one of our tools (runs in a worker thread: it may wait for a command)."""
    args = args if isinstance(args, dict) else {}
    if name == "server_status":
        return _result(status_text())
    if not ai_console.active("mcp"):
        return _result(OFF_TEXT, True)
    try:
        if name == "server_run":
            r = ai_console.run(args.get("command"), WHO, args.get("timeout", 60), args.get("cwd") or None, bool(args.get("background")))
            if "job" in r and "output" not in r:
                return _result("Started background job %s. Follow it with server_job." % r["job"])
            text = r["output"] + ("\n" if r["output"] and not r["output"].endswith("\n") else "")
            text += "[exit code %s, %s s%s]" % (r["code"], r["seconds"], ", output cut to its last 256 KB" if r.get("truncated") else "")
            if r.get("timed_out"):
                text += "\n" + r["hint"]
            return _result(text, r["code"] != 0)
        if name == "server_job":
            r = ai_console.job(str(args.get("id", "")), args.get("from", 0))
            text = "Job %s: %s%s. Output from byte %d (next %d of %d):\n%s" % (
                r["job"], r["state"], "" if r["code"] is None else " (exit code %s)" % r["code"], r["from"], r["next"], r["size"], r["output"])
            return _result(text, r["state"] == "failed")
        if name == "server_job_stop":
            stopped = ai_console.kill_job(str(args.get("id", "")), WHO)
            return _result("Stopped." if stopped else "That job had already ended.")
        if name == "server_read_file":
            data = ai_console.read_file(args.get("path"), WHO)
            try:
                start = max(0, min(int(args.get("from") or 0), len(data)))
            except (TypeError, ValueError):
                start = 0
            part = data[start:start + READ_MAX]
            more = "" if start + len(part) >= len(data) else "\n[bytes %d-%d of %d; continue with from=%d]" % (start, start + len(part), len(data), start + len(part))
            try:
                if b"\x00" in part:
                    raise UnicodeDecodeError("utf-8", b"", 0, 1, "binary")
                return _result(part.decode("utf-8") + more)
            except UnicodeDecodeError:
                return _result("[binary file, base64]\n" + base64.b64encode(part).decode() + more)
        if name == "server_write_file":
            content = args.get("content")
            if not isinstance(content, str):
                return _result("content must be a string", True)
            data = _decode(content, args.get("encoding"))
            if args.get("append"):
                p = ai_console._abs(args.get("path"))
                if os.path.exists(p) and os.path.getsize(p) + len(data) > ai_console.FILE_MAX:
                    return _result("over 50 MB: use the HTTP upload (see server_status)", True)
                os.makedirs(os.path.dirname(p) or "/", exist_ok=True)
                with open(p, "ab") as f:
                    f.write(data)
                if isinstance(args.get("mode"), str) and re.match(r"^[0-7]{3,4}$", args["mode"]):
                    os.chmod(p, int(args["mode"], 8))
                ai_console.log(WHO, "write", "%s (+%d bytes)" % (p, len(data)))
            else:
                p = ai_console.write_file(args.get("path"), data, WHO, args.get("mode"))["path"]
            size, sha = _sha256(p)
            return _result("Wrote %s: now %d bytes, sha256 %s." % (p, size, sha))
        if name == "server_apply_patch":
            return _apply_patch(args)
    except ai_console.Refused as e:
        return _result(str(e), True)
    except Exception as e:
        return _result("%s: %s" % (type(e).__name__, e), True)
    return _result("unknown tool %s" % name, True)


def _decode(content, encoding):
    if encoding == "base64":
        return base64.b64decode(content)
    if encoding == "gzip+base64":
        return gzip.decompress(base64.b64decode(content))
    return content.encode("utf-8")


def _sha256(path):
    h, n = hashlib.sha256(), 0
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk); n += len(chunk)
    return n, h.hexdigest()


def _apply_patch(args):
    """patch(1) with a dry run first: all or nothing, no .orig/.rej left behind."""
    cwd = ai_console._abs(args.get("cwd"))
    if not os.path.isdir(cwd):
        return _result("no such folder: %s" % cwd, True)
    text = args.get("patch")
    if not isinstance(text, str) or not text.strip():
        return _result("patch is empty", True)
    data = _decode(text, args.get("encoding"))
    if len(data) > PATCH_MAX:
        return _result("patch over 8 MB: upload it over HTTP and run patch with server_run", True)
    try:
        strip = max(0, min(int(args.get("strip", 1)), 9))
    except (TypeError, ValueError):
        strip = 1
    fd, tmp = tempfile.mkstemp(prefix=".supercharge-patch-")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        base = ["patch", "-p%d" % strip, "--forward", "--batch", "--no-backup-if-mismatch", "-r", "-", "-d", cwd, "-i", tmp]
        dry = subprocess.run(base + ["--dry-run"], capture_output=True, text=True, timeout=60)
        if dry.returncode != 0:
            return _result("The patch does not fit; nothing was changed.\n" + (dry.stdout + dry.stderr).strip(), True)
        if args.get("check_only"):
            return _result("The patch fits (nothing changed, check only).\n" + dry.stdout.strip())
        run = subprocess.run(base, capture_output=True, text=True, timeout=60)
        ai_console.log(WHO, "patch", "%s (%d bytes)" % (cwd, len(data)))
        return _result((run.stdout + run.stderr).strip() or "Applied.", run.returncode != 0)
    finally:
        os.unlink(tmp)


# ------------------------------------------------------------------------------------------ MCP over HTTP
class TooBig(Exception):
    pass


async def _read_body(reader, headers):
    te = ",".join(v for k, v in headers if k.lower() == "transfer-encoding").lower()
    if "chunked" in te:
        out = b""
        while True:
            line = await reader.readuntil(b"\r\n")
            size = int(line.split(b";", 1)[0].strip() or b"0", 16)
            if size == 0:
                while (await reader.readuntil(b"\r\n")) != b"\r\n":
                    pass
                return out
            if len(out) + size > BODY_MAX:
                raise TooBig()
            out += await reader.readexactly(size + 2)
            out = out[:-2]
    cl = [v for k, v in headers if k.lower() == "content-length"]
    n = int(cl[0]) if cl else 0
    if n > BODY_MAX:
        raise TooBig()
    return await reader.readexactly(n) if n > 0 else b""


def _dechunk(b):
    out, i = b"", 0
    while True:
        j = b.find(b"\r\n", i)
        if j < 0:
            return out
        size = int(b[i:j].split(b";", 1)[0].strip() or b"0", 16)
        if size == 0:
            return out
        out += b[j + 2:j + 2 + size]
        i = j + 2 + size + 2


SKIP_UP = ("content-length", "transfer-encoding", "connection", "keep-alive", "proxy-connection", "accept-encoding")


async def upstream(port, request_line, headers, body, timeout=120):
    """Send one request to Umbrel and read the whole answer: (status, [(k, v)], body, status line)."""
    r, w = await asyncio.wait_for(asyncio.open_connection("127.0.0.1", port), 10)
    try:
        out = [request_line] + ["%s: %s" % (k, v) for k, v in headers if k.lower() not in SKIP_UP]
        out += ["Content-Length: %d" % len(body), "Accept-Encoding: identity", "Connection: close"]
        w.write(("\r\n".join(out) + "\r\n\r\n").encode("latin-1") + body)
        await w.drain()
        data = await asyncio.wait_for(r.read(-1), timeout)
    finally:
        w.close()
    head, _, rbody = data.partition(b"\r\n\r\n")
    lines = head.decode("latin-1").split("\r\n")
    rh = [(ln.split(":", 1)[0].strip(), ln.split(":", 1)[1].strip()) for ln in lines[1:] if ":" in ln]
    if "chunked" in ",".join(v for k, v in rh if k.lower() == "transfer-encoding").lower():
        rbody = _dechunk(rbody)
    try:
        code = int(lines[0].split(" ", 2)[1])
    except (IndexError, ValueError):
        code = 502
    return code, rh, rbody, lines[0]


def _edit_messages(body, ctype, fn):
    """Apply fn to each JSON-RPC message in an answer (plain JSON or an event stream); the new body."""
    if "text/event-stream" in ctype:
        out = []
        for ln in body.decode("utf-8", "replace").split("\n"):
            if ln.startswith("data:"):
                try:
                    msg = json.loads(ln[5:].strip())
                    ln = "data: " + json.dumps(fn(msg), separators=(",", ":"))
                except ValueError:
                    pass
            out.append(ln)
        return "\n".join(out).encode("utf-8")
    try:
        msg = json.loads(body)
    except ValueError:
        return body
    msg = [fn(m) for m in msg] if isinstance(msg, list) else fn(msg)
    return json.dumps(msg, separators=(",", ":")).encode("utf-8")


def https_only(msg):
    res = msg.get("result") if isinstance(msg, dict) else None
    if isinstance(res, dict) and isinstance(res.get("instructions"), str):
        res["instructions"] = https_urls(res["instructions"])
    return msg


def add_tools(msg):
    res = msg.get("result") if isinstance(msg, dict) else None
    if isinstance(res, dict) and isinstance(res.get("tools"), list):
        have = {t.get("name") for t in res["tools"] if isinstance(t, dict)}
        res["tools"] += [t for t in TOOLS if t["name"] not in have]
    return msg


HTTP_MCP = re.compile(r"http://([A-Za-z0-9.-]+(?::\d+)?)/mcp")


def https_urls(text):
    """Umbrel only sees the router's plain http, so it tells agents http://<domain>/mcp; visitors come through
    Cloudflare's https, and a token must never be sent over plain http."""
    return HTTP_MCP.sub(r"https://\1/mcp", text)


def add_instructions(msg):
    res = msg.get("result") if isinstance(msg, dict) else None
    if isinstance(res, dict) and isinstance(res.get("instructions"), str):
        res["instructions"] = https_urls(res["instructions"])
    if isinstance(res, dict):
        extra = ("Supercharge: the server_* tools give root access to the whole server while the owner has "
                 "Supercharge on. " + status_text())
        res["instructions"] = ((res.get("instructions") or "") + " " + extra).strip()
    return msg


def _answer(writer, status_line, headers, body, keep):
    out = [status_line] + ["%s: %s" % (k, v) for k, v in headers if k.lower() not in SKIP_UP + ("content-encoding",)]
    out += ["Content-Length: %d" % len(body)]
    if not keep:
        out.append("Connection: close")
    writer.write(("\r\n".join(out) + "\r\n\r\n").encode("latin-1") + body)


def _ping_headers(headers, extra=()):
    """Headers for an internal auth ping to Umbrel's /mcp: drop framing headers and MCP-Protocol-Version
    so newer revisions (e.g. 2026-07-28 requiring per-request _meta) do not break token verification."""
    drop = ("content-type", "accept", "transfer-encoding", "content-length", "mcp-protocol-version")
    keep = [(k, v) for k, v in list(headers) + list(extra) if k.lower() not in drop]
    return keep + [("Content-Type", "application/json"), ("Accept", "application/json, text/event-stream")]


async def handle_mcp(reader, writer, request_line, headers, keep, port, extra_headers=()):
    """One POST /mcp from an agent. Returns whether the visitor's connection may carry another request."""
    try:
        body = await _read_body(reader, headers)
    except TooBig:
        writer.write(b"HTTP/1.1 413 Payload Too Large\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        return False
    up_headers = list(headers) + list(extra_headers)
    ping_headers = _ping_headers(headers, extra_headers)
    try:
        msg = json.loads(body) if body else None
    except ValueError:
        msg = None
    method = msg.get("method") if isinstance(msg, dict) else None
    params = msg.get("params") if isinstance(msg, dict) and isinstance(msg.get("params"), dict) else {}
    opts = ai_console.status()["opts"]

    if method == "tools/call" and params.get("name") in GUARDED:
        # Umbrel's update_app goes through the update guard (token checked by Umbrel first, as for our tools)
        ping = json.dumps({"jsonrpc": "2.0", "id": "studio-auth", "method": "ping"}).encode()
        code, rh, rb, sl = await upstream(port, request_line, ping_headers, ping, 30)
        if code != 200:
            _answer(writer, sl, rh, rb, keep)
            return keep
        loop = asyncio.get_running_loop()
        result = await loop.run_in_executor(None, guarded_update, params.get("arguments"))
        out = json.dumps({"jsonrpc": "2.0", "id": msg.get("id"), "result": result}, separators=(",", ":")).encode()
        _answer(writer, "HTTP/1.1 200 OK", [("Content-Type", "application/json"), ("Cache-Control", "no-store")], out, keep)
        return keep

    if method == "tools/call" and params.get("name") in OURS and opts.get("mcp"):
        # our tool: only for an agent Umbrel itself accepts (same token, asked with a ping)
        ping = json.dumps({"jsonrpc": "2.0", "id": "studio-auth", "method": "ping"}).encode()
        code, rh, rb, sl = await upstream(port, request_line, ping_headers, ping, 30)
        if code != 200:
            _answer(writer, sl, rh, rb, keep)
            return keep
        loop = asyncio.get_running_loop()
        result = await loop.run_in_executor(None, call_tool, params.get("name"), params.get("arguments"))
        out = json.dumps({"jsonrpc": "2.0", "id": msg.get("id"), "result": result}, separators=(",", ":")).encode()
        _answer(writer, "HTTP/1.1 200 OK", [("Content-Type", "application/json"), ("Cache-Control", "no-store")], out, keep)
        return keep

    code, rh, rb, sl = await upstream(port, request_line, up_headers, body)
    if code == 200 and method in ("tools/list", "initialize"):
        ctype = next((v for k, v in rh if k.lower() == "content-type"), "").lower()
        if method == "tools/list" and opts.get("mcp"):
            rb = _edit_messages(rb, ctype, add_tools)
        elif method == "initialize":
            rb = _edit_messages(rb, ctype, add_instructions if opts.get("mcp") else https_only)
    _answer(writer, sl, rh, rb, keep)
    return keep


# ------------------------------------------------------------------------------------------ file transfer over HTTP
async def _token_ok(port, headers, extra):
    """Umbrel itself decides whether the agent's token is good: a ping on its behalf to /mcp."""
    keep = _ping_headers(headers, extra)
    ping = json.dumps({"jsonrpc": "2.0", "id": "studio-auth", "method": "ping"}).encode()
    try:
        code, _, _, _ = await upstream(port, "POST /mcp HTTP/1.1", keep, ping, 30)
    except (OSError, asyncio.TimeoutError):
        return False
    return code == 200


def _say(writer, code, obj, keep, reason=""):
    body = json.dumps(obj).encode()
    reasons = {200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 411: "Length Required",
               413: "Payload Too Large", 423: "Locked", 500: "Internal Server Error"}
    head = ["HTTP/1.1 %d %s" % (code, reason or reasons.get(code, "Error")), "Content-Type: application/json",
            "Cache-Control: no-store", "Content-Length: %d" % len(body)]
    if code == 401:
        head.append("WWW-Authenticate: Bearer")
    if not keep:
        head.append("Connection: close")
    writer.write(("\r\n".join(head) + "\r\n\r\n").encode() + body)


async def handle_transfer(reader, writer, method, target, headers, keep, port, extra=()):
    """GET /mcp/server/download?path=  and  POST /mcp/server/upload?path=&mode=  (kit 2.28)."""
    u = urllib.parse.urlsplit(target)
    q = urllib.parse.parse_qs(u.query)
    upload = u.path.endswith("/upload")
    if upload != (method == "POST") or method not in ("GET", "POST"):
        _say(writer, 400, {"error": "download is GET, upload is POST"}, False)
        return False
    has_body = upload or any(k.lower() in ("content-length", "transfer-encoding") for k, _ in headers)
    auth = next((v for k, v in headers if k.lower() == "authorization"), "")
    if not auth.lower().startswith("bearer ") or not await _token_ok(port, headers, extra):
        _say(writer, 401, {"error": "Unauthorized"}, keep and not has_body)
        return keep and not has_body
    if not ai_console.active("mcp"):
        _say(writer, 423, {"error": OFF_TEXT}, keep and not has_body)
        return keep and not has_body
    try:
        path = ai_console._abs((q.get("path") or [""])[0])
    except ai_console.Refused as e:
        _say(writer, 400, {"error": str(e)}, keep and not has_body)
        return keep and not has_body
    if not upload:
        if not os.path.isfile(path):
            _say(writer, 404, {"error": "no such file: %s" % path}, keep)
            return keep
        size = os.path.getsize(path)
        name = os.path.basename(path).replace('"', "")
        head = ["HTTP/1.1 200 OK", "Content-Type: application/octet-stream", "Content-Length: %d" % size, "Cache-Control: no-store",
                'Content-Disposition: attachment; filename="%s"' % name]
        if not keep:
            head.append("Connection: close")
        writer.write(("\r\n".join(head) + "\r\n\r\n").encode())
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(256 * 1024), b""):
                writer.write(chunk)
                await writer.drain()
        ai_console.log(WHO, "download", "%s (%d bytes)" % (path, size))
        return keep
    cl = [v for k, v in headers if k.lower() == "content-length"]
    if not cl:
        _say(writer, 411, {"error": "send Content-Length"}, False)
        return False
    n = int(cl[0])
    if n > TRANSFER_MAX:
        _say(writer, 413, {"error": "over 4 GB"}, False)
        return False
    folder = os.path.dirname(path) or "/"
    os.makedirs(folder, exist_ok=True)
    keep_mode = (os.stat(path).st_mode & 0o7777) if os.path.exists(path) else 0o644
    mode = (q.get("mode") or [""])[0]
    fd, tmp = tempfile.mkstemp(dir=folder, prefix=".supercharge-upload-")
    h, got = hashlib.sha256(), 0
    try:
        with os.fdopen(fd, "wb") as f:
            while got < n:
                chunk = await reader.read(min(256 * 1024, n - got))
                if not chunk:
                    raise ConnectionError("upload cut off")
                f.write(chunk); h.update(chunk); got += len(chunk)
        os.chmod(tmp, int(mode, 8) if re.match(r"^[0-7]{3,4}$", mode) else keep_mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    ai_console.log(WHO, "upload", "%s (%d bytes)" % (path, got))
    _say(writer, 200, {"ok": True, "path": path, "bytes": got, "sha256": h.hexdigest()}, keep)
    return keep


# ------------------------------------------------------------------------------------------ Terminal
def wants_shell(target):
    """Umbrel's own Terminal (no appId), with the Terminal option on while Supercharge is on."""
    q = urllib.parse.parse_qs(urllib.parse.urlsplit(target).query)
    return not q.get("appId") and ai_console.active("terminal")


def _frame(payload, opcode=1):
    n = len(payload)
    if n < 126:
        head = struct.pack("!BB", 0x80 | opcode, n)
    elif n < 65536:
        head = struct.pack("!BBH", 0x80 | opcode, 126, n)
    else:
        head = struct.pack("!BBQ", 0x80 | opcode, 127, n)
    return head + payload


async def _read_frame(reader):
    b1, b2 = await reader.readexactly(2)
    opcode, n = b1 & 0x0F, b2 & 0x7F
    if n == 126:
        n = struct.unpack("!H", await reader.readexactly(2))[0]
    elif n == 127:
        n = struct.unpack("!Q", await reader.readexactly(8))[0]
    if n > 4 * 1024 * 1024:
        raise ConnectionError("frame too big")
    mask = await reader.readexactly(4) if b2 & 0x80 else b""
    data = await reader.readexactly(n) if n else b""
    if mask:
        data = bytes(c ^ mask[i % 4] for i, c in enumerate(data))
    return opcode, data


async def host_shell(reader, writer, target):
    """Serve a root shell on the server over the visitor's (already switched) websocket."""
    q = urllib.parse.parse_qs(urllib.parse.urlsplit(target).query)
    def num(k, d):
        try:
            return max(10, min(500, int((q.get(k) or [d])[0])))
        except ValueError:
            return d
    cols, rows = num("cols", 80), num("rows", 24)
    pid, fd = pty.fork()
    if pid == 0:     # the shell
        try:
            os.chdir("/root")
        except OSError:
            pass
        env = dict(ai_console.ENV, TERM="xterm-256color", PS1="\\[\\e[33m\\]root@server (supercharged)\\[\\e[0m\\]:\\w# ")
        os.execvpe("bash", ["bash", "--norc", "-i"], env)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    os.set_blocking(fd, False)
    loop = asyncio.get_running_loop()
    dec = codecs.getincrementaldecoder("utf-8")("replace")
    started = time.time()
    ai_console.log("Terminal", "shell", "root shell on the server opened")
    st = ai_console.status()
    writer.write(_frame(("\x1b[33mSupercharged: this is a root shell on the server itself (not inside umbrelOS), for %s more. "
                         "It closes when Supercharge ends. Type exit to leave.\x1b[0m\r\n" % _left(st["left"])).encode()))
    done = asyncio.Event()

    def readable():
        try:
            data = os.read(fd, 65536)
        except BlockingIOError:
            return
        except OSError:
            data = b""
        if not data:
            done.set()
            return
        text = dec.decode(data)
        if text:
            writer.write(_frame(text.encode("utf-8")))

    loop.add_reader(fd, readable)

    async def from_browser():
        try:
            while True:
                opcode, data = await _read_frame(reader)
                if opcode == 8:
                    break
                if opcode == 9:
                    writer.write(_frame(data, 10))
                elif opcode in (0, 1, 2) and data:
                    os.write(fd, data)
        except (asyncio.IncompleteReadError, ConnectionError, OSError):
            pass
        done.set()

    async def watch():
        while not done.is_set():
            await asyncio.sleep(3)
            if not ai_console.active("terminal"):
                why = "Supercharge ended" if not ai_console.status()["on"] else "The Terminal part of Supercharge was switched off"
                writer.write(_frame(("\r\n\x1b[33m%s: the server shell is closed.\x1b[0m\r\n" % why).encode()))
                done.set()

    tasks = [asyncio.ensure_future(from_browser()), asyncio.ensure_future(watch())]
    try:
        await done.wait()
    finally:
        loop.remove_reader(fd)
        for t in tasks:
            t.cancel()
        try:
            os.killpg(os.getpgid(pid), signal.SIGHUP)
        except OSError:
            pass
        try:
            os.close(fd)
        except OSError:
            pass
        for _ in range(20):
            try:
                if os.waitpid(pid, os.WNOHANG)[0]:
                    break
            except ChildProcessError:
                break
            await asyncio.sleep(0.05)
        else:
            try:
                os.kill(pid, signal.SIGKILL)
                os.waitpid(pid, 0)
            except OSError:
                pass
        try:
            writer.write(_frame(struct.pack("!H", 1000), 8))
            await asyncio.wait_for(writer.drain(), 5)
        except Exception:
            pass
        ai_console.log("Terminal", "shell", "closed after %d min" % max(1, round((time.time() - started) / 60)))
