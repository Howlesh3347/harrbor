#!/usr/bin/env python3
"""Regression tests for supercharge.py + ai_console.py (isolated state, ephemeral fake Umbrel)."""
import asyncio
import base64
import gzip
import http.server
import json
import os
import shutil
import socketserver
import sys
import tempfile
import threading
import unittest

TMP = tempfile.mkdtemp(prefix="test-supercharge-")
os.environ["AI_CONSOLE_STATE"] = os.path.join(TMP, "ai-state")

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(KIT, "umbrel-studio"))

import ai_console  # noqa: E402
import supercharge  # noqa: E402

GOOD_TOKEN = "umbrelmcp_test_token_1234567890"


class FakeUmbrelHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(n)
        auth = self.headers.get("Authorization") or ""
        if auth != "Bearer " + GOOD_TOKEN:
            self.send_response(401)
            self.end_headers()
            self.wfile.write(b'{"error":"unauthorized"}')
            return
        msg = json.loads(raw.decode() or "{}")
        proto = self.headers.get("MCP-Protocol-Version") or ""
        params = msg.get("params") if isinstance(msg.get("params"), dict) else {}
        if proto == "2026-07-28" and "_meta" not in params:
            self.send_response(400)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(b'{"error":{"code":-32602,"message":"missing required per-request envelope key(s): _meta"}}')
            return
        method = msg.get("method")
        if method == "ping":
            res = {}
        elif method == "initialize":
            res = {"protocolVersion": "2025-03-26", "instructions": "Upload URL: http://harrbor.com/mcp/files/upload"}
        elif method == "tools/list":
            res = {"tools": [{"name": "get_system_info"}]}
        else:
            res = {"ok": True}
        out = json.dumps({"jsonrpc": "2.0", "id": msg.get("id"), "result": res}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)


class ReusableTCPServer(socketserver.TCPServer):
    allow_reuse_address = True


class TestSupercharge(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.srv = ReusableTCPServer(("127.0.0.1", 0), FakeUmbrelHandler)
        cls.port = cls.srv.server_address[1]
        cls.th = threading.Thread(target=cls.srv.serve_forever, daemon=True)
        cls.th.start()
        ai_console.set_pin("84729103", old=None)
        ai_console.turn_on("84729103", minutes=30, who="test")
        ai_console.set_options(mcp=True, terminal=False)

    @classmethod
    def tearDownClass(cls):
        try:
            ai_console.turn_off("test")
        except Exception:
            pass
        cls.srv.shutdown()
        cls.srv.server_close()
        shutil.rmtree(TMP, ignore_errors=True)

    def _raw_handle(self, method, path, headers, body=b""):
        async def run():
            out_buf = bytearray()

            class FakeWriter:
                def write(self, data):
                    out_buf.extend(data)

                async def drain(self):
                    pass

                def close(self):
                    pass

            class FakeReader:
                def __init__(self, b):
                    self.buf = bytearray(b)

                async def read(self, n=-1):
                    if not self.buf:
                        return b""
                    if n < 0 or n >= len(self.buf):
                        d = bytes(self.buf)
                        self.buf.clear()
                        return d
                    d = bytes(self.buf[:n])
                    del self.buf[:n]
                    return d

                async def readexactly(self, n):
                    d = await self.read(n)
                    if len(d) < n:
                        raise asyncio.IncompleteReadError(d, n)
                    return d

            hdrs = list(headers)
            if body:
                hdrs = [(k, v) for k, v in hdrs if k.lower() != "content-length"]
                hdrs.append(("Content-Length", str(len(body))))
            if path in ("/mcp/server/download", "/mcp/server/upload") or path.startswith("/mcp/server/"):
                await supercharge.handle_transfer(FakeReader(body), FakeWriter(), method, path, hdrs, False, self.port)
            else:
                req_line = "%s %s HTTP/1.1" % (method, path)
                await supercharge.handle_mcp(FakeReader(body), FakeWriter(), req_line, hdrs, False, self.port)
            head, _, rbody = bytes(out_buf).partition(b"\r\n\r\n")
            code = int(head.decode("latin-1").split("\r\n")[0].split(" ", 2)[1])
            return code, head.decode("latin-1"), rbody

        return asyncio.run(run())

    def test_protocol_2026_07_28_server_status_and_run(self):
        hdrs = [("Host", "harrbor.com"), ("Authorization", "Bearer " + GOOD_TOKEN),
                ("MCP-Protocol-Version", "2026-07-28"), ("Content-Type", "application/json")]
        body = json.dumps({"jsonrpc": "2.0", "id": 10, "method": "tools/call",
                           "params": {"name": "server_status", "arguments": {}}}).encode()
        code, _, rbody = self._raw_handle("POST", "/mcp", hdrs, body)
        self.assertEqual(code, 200, "server_status failed with MCP-Protocol-Version 2026-07-28: %r" % rbody)
        res = json.loads(rbody.decode())
        self.assertIn("Supercharge is on", res["result"]["content"][0]["text"])

        body2 = json.dumps({"jsonrpc": "2.0", "id": 11, "method": "tools/call",
                            "params": {"name": "server_run", "arguments": {"command": "echo hello_2026"}}}).encode()
        code2, _, rbody2 = self._raw_handle("POST", "/mcp", hdrs, body2)
        self.assertEqual(code2, 200)
        res2 = json.loads(rbody2.decode())
        self.assertFalse(res2["result"]["isError"])
        self.assertIn("hello_2026", res2["result"]["content"][0]["text"])

    def test_protocol_2026_07_28_transfer_upload_download(self):
        target = os.path.join(TMP, "uploaded.txt")
        hdrs = [("Host", "harrbor.com"), ("Authorization", "Bearer " + GOOD_TOKEN),
                ("MCP-Protocol-Version", "2026-07-28")]
        code, _, rbody = self._raw_handle("POST", "/mcp/server/upload?path=" + target + "&mode=644", hdrs, b"abc123")
        self.assertEqual(code, 200, "upload failed: %r" % rbody)
        self.assertTrue(json.loads(rbody.decode())["ok"])

        code2, _, rbody2 = self._raw_handle("GET", "/mcp/server/download?path=" + target, hdrs)
        self.assertEqual(code2, 200)
        self.assertEqual(rbody2, b"abc123")

    def test_write_append_gzip_and_patch(self):
        p = os.path.join(TMP, "w.txt")
        r1 = supercharge.call_tool("server_write_file", {"path": p, "content": "line1\n"})
        self.assertFalse(r1["isError"])
        gz = base64.b64encode(gzip.compress(b"line2\n")).decode()
        r2 = supercharge.call_tool("server_write_file", {"path": p, "content": gz, "encoding": "gzip+base64", "append": True})
        self.assertFalse(r2["isError"])
        r3 = supercharge.call_tool("server_read_file", {"path": p})
        self.assertEqual(r3["content"][0]["text"], "line1\nline2\n")

        diff = "--- a/w.txt\n+++ b/w.txt\n@@ -1,2 +1,2 @@\n line1\n-line2\n+line2_patched\n"
        chk = supercharge.call_tool("server_apply_patch", {"cwd": TMP, "patch": diff, "check_only": True})
        self.assertFalse(chk["isError"])
        with open(p, encoding="utf-8") as f:
            self.assertEqual(f.read(), "line1\nline2\n")
        app = supercharge.call_tool("server_apply_patch", {"cwd": TMP, "patch": diff})
        self.assertFalse(app["isError"])
        with open(p, encoding="utf-8") as f:
            self.assertEqual(f.read(), "line1\nline2_patched\n")

        bad_diff = "--- a/w.txt\n+++ b/w.txt\n@@ -1,2 +1,2 @@\n nope\n-line2\n+x\n"
        bad = supercharge.call_tool("server_apply_patch", {"cwd": TMP, "patch": bad_diff})
        self.assertTrue(bad["isError"])
        with open(p, encoding="utf-8") as f:
            self.assertEqual(f.read(), "line1\nline2_patched\n")

    def test_initialize_https_rewrite_and_tools_list(self):
        hdrs = [("Host", "harrbor.com"), ("Authorization", "Bearer " + GOOD_TOKEN), ("Content-Type", "application/json")]
        c1, _, b1 = self._raw_handle("POST", "/mcp", hdrs, json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize"}).encode())
        self.assertEqual(c1, 200)
        inst = json.loads(b1.decode())["result"]["instructions"]
        self.assertIn("https://harrbor.com/mcp/files/upload", inst)
        self.assertNotIn("http://harrbor.com/mcp", inst)

        c2, _, b2 = self._raw_handle("POST", "/mcp", hdrs, json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}).encode())
        self.assertEqual(c2, 200)
        names = {t["name"] for t in json.loads(b2.decode())["result"]["tools"]}
        self.assertTrue({"server_run", "server_status", "server_apply_patch"}.issubset(names))

    def test_bad_token_and_supercharge_off(self):
        hdrs = [("Host", "harrbor.com"), ("Authorization", "Bearer wrong"), ("Content-Type", "application/json")]
        body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/call",
                           "params": {"name": "server_status", "arguments": {}}}).encode()
        code, _, _ = self._raw_handle("POST", "/mcp", hdrs, body)
        self.assertEqual(code, 401)

        ai_console.turn_off("test")
        try:
            r = supercharge.call_tool("server_run", {"command": "echo nope"})
            self.assertTrue(r["isError"])
            self.assertIn("Supercharge is off", r["content"][0]["text"])
        finally:
            ai_console.turn_on("84729103", minutes=30, who="test")


if __name__ == "__main__":
    unittest.main(verbosity=2)
