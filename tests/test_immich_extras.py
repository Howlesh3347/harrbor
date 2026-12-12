#!/usr/bin/env python3
"""Regression tests for Immich Extras (Upscale UI + Original-res Stack Comparison Slider) and app_router proxy."""

import asyncio
import importlib.util
import json
import os
import tempfile
import unittest

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STUDIO = os.path.join(KIT, "umbrel-studio")
ROUTER_PY = os.path.join(STUDIO, "app_router.py")


def load_router():
    spec = importlib.util.spec_from_file_location("app_router", ROUTER_PY)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class ImmichExtrasTests(unittest.TestCase):
    def test_static_assets_and_loader(self):
        js_path = os.path.join(STUDIO, "static", "immich-extras.js")
        css_path = os.path.join(STUDIO, "static", "immich-extras.css")
        self.assertTrue(os.path.isfile(js_path))
        self.assertTrue(os.path.isfile(css_path))
        with open(js_path, encoding="utf-8") as fp:
            js = fp.read()
        self.assertIn("/__studio_router/upscale/models", js)
        self.assertIn("/__studio_router/upscale/jobs", js)
        self.assertIn("/__studio_router/upscale/compress", js)
        self.assertIn("openCompressModal", js)
        self.assertIn("/original", js)
        self.assertIn("Compare", js)
        self.assertIn("asset-viewer-navbar-actions", js)
        self.assertIn("injectViewerMenu", js)
        self.assertIn("immich-asset-viewer", js)

        ar = load_router()
        self.assertIn(b"immich-extras.js", ar.HELPER_JS)
        self.assertIn(b"immich-extras.css", ar.HELPER_JS)

    def test_router_serves_extras_and_guards_upscale_proxy(self):
        ar = load_router()

        async def run():
            with tempfile.TemporaryDirectory() as td:
                ar.HOME = STUDIO
                ar.SECRET_FILE = os.path.join(td, "router-secret")
                with open(ar.SECRET_FILE, "wb") as f:
                    f.write(b"0123456789abcdef0123456789abcdef")

                async def fake_fs(reader, writer):
                    req = await reader.readuntil(b"\r\n\r\n")
                    first = req.decode("latin-1").split("\r\n")[0]
                    body = json.dumps({"default_model": "Wonder 4", "upstream_path": first.split(" ")[1]}).encode()
                    writer.write(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n" % len(body) + body)
                    await writer.drain()
                    writer.close()

                fs_srv = await asyncio.start_server(fake_fs, "127.0.0.1", 0)
                fs_port = fs_srv.sockets[0].getsockname()[1]

                orig_get = ar.APPS.get
                async def fake_get(aid):
                    if aid == "immich":
                        return {"id": "immich", "app_ip": "127.0.0.1", "app_port": 1, "proxy_port": 1, "umbrel_login": False}
                    if aid == "howlesh-foto-scale":
                        return {"id": "howlesh-foto-scale", "app_ip": "127.0.0.1", "app_port": fs_port, "proxy_port": fs_port, "umbrel_login": True}
                    return None
                ar.APPS.get = fake_get
                orig_immich_ok = ar._immich_session_ok
                ar._immich_session_ok = lambda *a: False

                srv = await asyncio.start_server(ar.handle, "127.0.0.1", 0)
                port = srv.sockets[0].getsockname()[1]

                async def call(raw_req):
                    r, w = await asyncio.open_connection("127.0.0.1", port)
                    w.write(raw_req)
                    await w.drain()
                    data = await r.read()
                    w.close()
                    return data

                try:
                    res_js = await call(b"GET /__studio_router/immich-extras.js HTTP/1.1\r\nHost: immich.harrbor.com\r\nConnection: close\r\n\r\n")
                    self.assertTrue(res_js.startswith(b"HTTP/1.1 200 OK"))

                    res_unauth = await call(b"GET /__studio_router/upscale/models HTTP/1.1\r\nHost: immich.harrbor.com\r\nConnection: close\r\n\r\n")
                    self.assertTrue(res_unauth.startswith(b"HTTP/1.1 401 Unauthorized"))

                    import time
                    tok = ar.sign({"k": "c", "h": "immich.harrbor.com", "exp": time.time() + 3600})
                    res_ok = await call(
                        ("GET /__studio_router/upscale/models HTTP/1.1\r\nHost: immich.harrbor.com\r\nCookie: %s=%s\r\nConnection: close\r\n\r\n" % (ar.COOKIE, tok)).encode()
                    )
                    self.assertTrue(res_ok.startswith(b"HTTP/1.1 200 OK"))
                    payload = json.loads(res_ok.split(b"\r\n\r\n", 1)[1].decode())
                    self.assertEqual(payload["upstream_path"], "/api/upscale/models")
                finally:
                    ar.APPS.get = orig_get
                    ar._immich_session_ok = orig_immich_ok
                    srv.close()
                    fs_srv.close()
                    await srv.wait_closed()
                    await fs_srv.wait_closed()

        asyncio.run(run())


if __name__ == "__main__":
    unittest.main()
