#!/usr/bin/env python3
"""Regression tests for Foto Scale Send-to-Immich + Gigapixel Cloud Upscale queue & worker API."""

import os
import subprocess
import sys
import tempfile
import unittest

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FOTO_APP = os.path.join(KIT, "foto-scale", "app")
sys.path.insert(0, FOTO_APP)

from fotoscale.config import Settings, GIGAPIXEL_DEFAULT_MODEL, GIGAPIXEL_DEFAULT_SCALE  # noqa: E402
from fotoscale.db import Jobs  # noqa: E402
from fotoscale.immich import Immich  # noqa: E402


IN_CONTAINER_HTTP_TEST = r"""
import asyncio, io, json, os, socket, tempfile, threading, time, urllib.request, urllib.error
import uvicorn
from PIL import Image
from fotoscale.config import Settings, GIGAPIXEL_DEFAULT_MODEL, GIGAPIXEL_DEFAULT_SCALE
from fotoscale.db import Jobs
from fotoscale.server import create_app

class FakeImmich:
    def __init__(self):
        self.uploaded = []
        self.copied = []
        self.stacked = []
    def asset(self, aid):
        return {"id": aid, "originalFileName": "sample.png", "fileCreatedAt": "2026-12-10T10:00:00Z", "stack": None}
    def upload(self, path, device_asset_id, created, modified=None, filename=None):
        with Image.open(path) as im:
            fmt = im.format
        self.uploaded.append({"filename": filename, "format": fmt})
        return {"id": "asset-upscaled-1", "status": "created"}
    def copy_albums(self, src, dst):
        self.copied.append((src, dst))
    def download(self, aid, dst):
        buf = io.BytesIO()
        Image.new("RGBA", (80, 60), (200, 90, 40, 255)).save(buf, "PNG")
        with open(dst, "wb") as fp:
            fp.write(buf.getvalue())
        return dst
    def stack_on_top(self, orig_id, new_id):
        self.stacked.append([new_id, orig_id])
        return {"id": "stack-new-1", "primaryAssetId": new_id}

class FakePipe:
    def __init__(self, td, im):
        self.work = os.path.join(td, "work")
        self.thumbs = os.path.join(td, "thumbs")
        os.makedirs(self.work, exist_ok=True)
        os.makedirs(self.thumbs, exist_ok=True)
        self.topaz_state = {"signed_in": True, "error": "", "checked": 0}
        self.wake = threading.Event()
        self._im = im
    def immich(self):
        return self._im
    def thumb_path(self, jid):
        return os.path.join(self.thumbs, "%s.jpg" % jid)

class Ctx:
    def __init__(self, td):
        self.data_dir = td
        self.settings = Settings(td)
        self.settings.update({"immich_key": "test-immich-key"})
        self.jobs = Jobs(td)
        self.fake_im = FakeImmich()
        self.pipeline = FakePipe(td, self.fake_im)

s = socket.socket()
s.bind(("127.0.0.1", 0))
port = s.getsockname()[1]
s.close()

with tempfile.TemporaryDirectory() as td:
    ctx = Ctx(td)
    app = create_app(ctx)
    cfg = uvicorn.Config(app, host="127.0.0.1", port=port, log_level="error")
    srv = uvicorn.Server(cfg)
    t = threading.Thread(target=srv.run, daemon=True)
    t.start()
    for _ in range(50):
        if getattr(srv, "started", False):
            break
        time.sleep(0.05)
    base = f"http://127.0.0.1:{port}"
    tok = ctx.settings.get("capture_token")

    with urllib.request.urlopen(base + "/api/upscale/models") as r:
        models = json.loads(r.read().decode())
    assert models["default_model"] == GIGAPIXEL_DEFAULT_MODEL
    assert models["default_scale"] == GIGAPIXEL_DEFAULT_SCALE

    # Unauthorized worker request -> 401
    try:
        urllib.request.urlopen(urllib.request.Request(base + "/api/ext/worker/heartbeat", data=b"{}", method="POST", headers={"Content-Type": "application/json"}))
        raise AssertionError("expected 401")
    except urllib.error.HTTPError as e:
        assert e.code == 401

    # Enqueue upscale job -> create
    req = urllib.request.Request(base + "/api/upscale/jobs", data=json.dumps({"assetIds": ["orig-asset-1"], "model": "Wonder 4", "scale": "6x"}).encode(), method="POST", headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req) as r:
        assert r.status == 201
        jid = json.loads(r.read().decode())["jobs"][0]["id"]

    # Upload PNG result -> converted to WebP q90 + stacked on top
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), (40, 120, 220)).save(buf, "PNG")
    r_up = urllib.request.Request(base + f"/api/ext/worker/jobs/{jid}/result", data=buf.getvalue(), method="POST", headers={"X-Foto-Scale-Token": tok, "Content-Type": "application/octet-stream"})
    with urllib.request.urlopen(r_up) as r:
        assert r.status == 200
        body = json.loads(r.read().decode())
        assert body["job"]["status"] == "done"

    assert ctx.fake_im.uploaded[0]["filename"] == "sample-wonder4-6x.webp"
    assert ctx.fake_im.uploaded[0]["format"] == "WEBP"
    assert ctx.fake_im.copied == [("orig-asset-1", "asset-upscaled-1")]
    assert ctx.fake_im.stacked == [["asset-upscaled-1", "orig-asset-1"]]

    # Compress & convert to WebP on server -> never claimed by PC worker, converts to WEBP & stacks
    c_req = urllib.request.Request(
        base + "/api/upscale/compress",
        data=json.dumps({"assetIds": ["orig-cmp-1"], "quality": 90, "stack": True}).encode(),
        method="POST",
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(c_req) as r:
        assert r.status == 201
        cid = json.loads(r.read().decode())["jobs"][0]["id"]
    assert ctx.jobs.claim_upscale("win-test", limit=5) == []
    done_job = None
    for _ in range(60):
        st = ctx.jobs.get_upscale(cid)
        if st and st["status"] in ("done", "failed"):
            done_job = st
            break
        time.sleep(0.05)
    assert done_job and done_job["status"] == "done", done_job
    assert ctx.fake_im.uploaded[-1]["filename"] == "sample-webp-q90.webp"
    assert ctx.fake_im.uploaded[-1]["format"] == "WEBP"
    assert ("orig-cmp-1", "asset-upscaled-1") in ctx.fake_im.copied
    assert ["asset-upscaled-1", "orig-cmp-1"] in ctx.fake_im.stacked


    # worker_run_mode setting validation & /api/ext/worker/pending-count
    with urllib.request.urlopen(base + "/api/ext/worker/pending-count", timeout=5) if False else urllib.request.urlopen(
        urllib.request.Request(base + "/api/ext/worker/pending-count", headers={"X-Foto-Scale-Token": tok})
    ) as r:
        pc = json.loads(r.read().decode())
    assert pc["pending"] == 0 and pc["run_mode"] == "system_startup", pc
    s_req = urllib.request.Request(
        base + "/api/settings",
        data=json.dumps({"worker_run_mode": "harrbor_startup"}).encode(),
        method="PUT",
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(s_req) as r:
        assert r.status == 200
    ctx.jobs.enqueue_upscale("orig-p1", "p1.png", "Wonder 4", "6x")
    with urllib.request.urlopen(
        urllib.request.Request(base + "/api/ext/worker/pending-count", headers={"X-Foto-Scale-Token": tok})
    ) as r:
        pc2 = json.loads(r.read().decode())
    assert pc2["pending"] == 1 and pc2["run_mode"] == "harrbor_startup", pc2

    srv.should_exit = True
    ctx.jobs.close()
    t.join(2)
"""


class FotoScaleUpscaleTests(unittest.TestCase):
    def test_queue_dedup_claim_and_lease_expiry(self):
        with tempfile.TemporaryDirectory() as td:
            jobs = Jobs(td)
            try:
                j1, c1 = jobs.enqueue_upscale("a1", "one.png", "Wonder 4", "6x")
                j1_dup, c1_dup = jobs.enqueue_upscale("a1", "one.png", "Wonder 4", "6x")
                self.assertTrue(c1)
                self.assertFalse(c1_dup)
                self.assertEqual(j1["id"], j1_dup["id"])

                j2, _ = jobs.enqueue_upscale("a2", "two.png", "Wonder 4", "6x")
                j3, _ = jobs.enqueue_upscale("a3", "three.png", "Wonder 3.5", "4x")

                claimed = jobs.claim_upscale("win-test", limit=2, lease_seconds=10, now=1000.0)
                self.assertEqual([x["id"] for x in claimed], [j1["id"], j2["id"]])
                self.assertEqual(claimed[0]["attempts"], 1)

                next_claim = jobs.claim_upscale("win-test", limit=2, lease_seconds=10, now=1005.0)
                self.assertEqual([x["id"] for x in next_claim], [j3["id"]])

                reclaimed = jobs.claim_upscale("win-test-2", limit=2, lease_seconds=10, now=1020.0)
                self.assertEqual(len(reclaimed), 2)
                self.assertEqual({x["id"] for x in reclaimed}, {j1["id"], j2["id"]})

                self.assertFalse(jobs.worker_status(stale_seconds=60, now=2000.0)["worker_online"])
                jobs.heartbeat_worker("win-test", "DESKTOP", "auto", 1, now=2000.0)
                self.assertTrue(jobs.worker_status(stale_seconds=60, now=2030.0)["worker_online"])
                self.assertFalse(jobs.worker_status(stale_seconds=60, now=2080.0)["worker_online"])
            finally:
                jobs.close()

    def test_stack_on_top_ordering(self):
        calls = []
        im = Immich("http://immich:2283", "k")
        im.asset = lambda aid: {
            "id": aid,
            "stack": {"id": "s1", "primaryAssetId": "old-top", "assets": [{"id": "old-top"}, {"id": aid}]},
        }
        im.stack = lambda ids: (calls.append(ids), {"id": "s2", "primaryAssetId": ids[0]})[1]
        res = im.stack_on_top("orig-1", "new-top")
        self.assertEqual(res["primaryAssetId"], "new-top")
        self.assertEqual(calls, [["new-top", "orig-1", "old-top"]])

    def test_extension_uses_send_to_immich(self):
        with open(os.path.join(FOTO_APP, "extension", "background.js"), encoding="utf-8") as fp:
            bg = fp.read()
        self.assertIn('"Send to Immich"', bg)
        self.assertNotIn("Download and Process with Harrbor", bg)

    def test_worker_result_converts_webp_and_stacks(self):
        res = subprocess.run(
            ["docker", "exec", "-i", "howlesh-foto-scale_web_1", "python3", "-"],
            input=IN_CONTAINER_HTTP_TEST,
            text=True,
            capture_output=True,
            timeout=30,
        )
        self.assertEqual(res.returncode, 0, msg=res.stderr + res.stdout)


    def test_worker_icon_has_transparent_corners(self):
        # Verify worker.py builds an RGBA icon with alpha==0 at corners (no black square border)
        gw_dir = os.path.join(KIT, "gigapixel-worker")
        with open(os.path.join(gw_dir, "worker.py"), encoding="utf-8") as fp:
            src = fp.read()
        script = (
            "import json, sys\n"
            "ns = {'__name__': 'worker_mod', '__file__': '/tmp/worker.py'}\n"
            "exec(json.loads(sys.stdin.read()), ns)\n"
            "im = ns['make_tray_icon_image']()\n"
            "assert im.mode == 'RGBA' and im.size == (64, 64) and im.getpixel((0, 0))[3] == 0, im.getpixel((0, 0))\n"
        )
        import json as _json
        res = subprocess.run(
            ["docker", "exec", "-i", "howlesh-foto-scale_web_1", "python3", "-c", script],
            input=_json.dumps(src),
            text=True,
            capture_output=True,
            timeout=20,
        )
        self.assertEqual(res.returncode, 0, msg=res.stderr + res.stdout)

if __name__ == "__main__":
    unittest.main()
