"""Automation: the queue in Photos' words, its settings, and rules for albums."""

import json
import tempfile
import unittest
from pathlib import Path

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

import automation
from worker import Worker


class FakeLibrary:
    def __init__(self):
        self.inside = {"a1": [], "a2": []}
        self.stacks = {}

    def albums(self):
        return [{"id": "a1", "name": "Wall/papers"}, {"id": "a2", "name": "Other"}]

    def pictures(self, album):
        return [[p, 1, 0, 1 if p.startswith("video") else 0, self.stacks.get(p, 1), False, "v", 0] for p in self.inside[album]]

    def picture(self, picture):
        return {"name": f"{picture}.png"}


class AutomationTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.library, self.asked, self.down = FakeLibrary(), [], False
        self.orders, self.states = [], {}
        self.settings = {"upscale_model": "Wonder 4", "paused": False, "immich_key": "•••", "immich_url": "http://x", "capture_token": "t"}

        def worker(request):
            if self.down:
                raise httpx.ConnectError("no")
            path = request.url.path
            self.asked.append((request.method, path, dict(request.url.params)))
            if path == "/api/status":
                return httpx.Response(200, json={
                    "page": 1, "pages": 3, "paused": False, "pc": {"seen": 5, "problem": ""},
                    "counts": {"queued": 1, "waiting": 2, "upscaling": 3, "upscaled": 4, "finished": 5, "failed": 6},
                    "jobs": [{"id": 7, "state": "finished", "mode": "upscale_reduce", "filename": "a.png", "reduced_from_mb": 88.9, "reduced_mb": 3.0,
                              "final_asset": "f", "orig_asset": "o", "width": 5, "thumb": True, "capture_secret": "x"}]})
            if path == "/api/orders":
                self.orders.append(json.loads(request.content))
                return httpx.Response(201, json={"taken": 1})
            if path.startswith("/api/pictures/"):
                return httpx.Response(200, json={"state": self.states.get(path.split("/")[-1], "")})
            if path == "/api/settings/token":
                return httpx.Response(200, json={"token": "hp_abc"})
            if path == "/api/settings":
                if request.method == "PUT":
                    self.settings |= json.loads(request.content)
                return httpx.Response(200, json={"settings": self.settings, "models": ["Wonder 4"], "factors": [2]})
            if path == "/api/jobs/7/retry":
                return httpx.Response(400, json={"error": "only failed jobs can be retried"})
            if path == "/api/upload":
                return httpx.Response(201, json={"job": 9})
            return httpx.Response(200, json={}) if path != "/api/extension/chrome" else httpx.Response(200, content=b"zip")

        self.config = automation.AutomationConfig(
            require_auth=lambda: None, library=self.library, file=Path(folder.name) / "automation.json",
            worker=Worker("http://worker", httpx.MockTransport(worker)))
        app = FastAPI()
        app.include_router(automation.create_automation_router(self.config))
        self.api = TestClient(app)
        self.rules = automation.Rules(self.config.file, self.library, self.config.worker)

    def test_the_queue(self):
        told = self.api.get("/api/v1/automation?view=finished&page=2").json()
        self.assertEqual(self.asked[-1][2], {"view": "finished", "page": "2"})
        self.assertEqual(told["counts"], {"todo": 10, "finished": 5, "failed": 6, "waiting": 2})
        self.assertEqual((told["jobs"][0]["picture"], told["jobs"][0]["label"]), ("f", "Upscale and reduce size"))
        self.assertFalse(told["pc"]["here"])
        self.assertNotIn("capture_secret", json.dumps(told))

    def test_says_what_went_wrong(self):
        answer = self.api.post("/api/v1/automation/jobs/7/retry")
        self.assertEqual((answer.status_code, answer.json()["detail"]), (400, "Only failed jobs can be retried."))
        self.down = True
        answer = self.api.get("/api/v1/automation")
        self.assertEqual(answer.status_code, 503)

    def test_settings_without_keys(self):
        told = self.api.get("/api/v1/automation/settings").json()
        self.assertEqual(set(told["settings"]), {"upscale_model", "paused"})
        self.assertTrue(self.api.put("/api/v1/automation/settings", json={"paused": True}).json()["settings"]["paused"])
        for key in ("immich_key", "immich_url", "capture_token"):
            self.assertEqual(self.api.put("/api/v1/automation/settings", json={key: "x"}).status_code, 400)

    def test_links_and_the_extension(self):
        self.assertEqual(self.api.get("/api/v1/automation/connection").json(), {"code": "https://api.harrbor.com#hp_abc"})
        self.assertEqual(self.api.post("/api/v1/automation/links", json={"url": "https://x.com/1"}).json(), {"job": 9})
        self.assertEqual(self.api.post("/api/v1/automation/links", json={"url": "file:///etc"}).status_code, 400)
        self.assertEqual(self.api.get("/api/v1/automation/extension/chrome").content, b"zip")
        self.assertEqual(self.api.get("/api/v1/automation/extension/other").status_code, 404)

    def test_a_rule_takes_only_what_is_new(self):
        self.library.inside["a1"] = ["old"]
        told = self.api.post("/api/v1/automation/rules", json={"album": "a1", "mode": "upscale_reduce"}).json()["rules"]
        self.assertEqual((told[0]["name"], told[0]["label"]), ("Wall/papers", "Upscale and reduce size"))
        self.assertEqual(self.rules.look(), 0, "what was there stays as it is")
        self.library.inside["a1"] = ["old", "new", "video", "stack", "done"]
        self.library.stacks["stack"], self.states["done"] = 2, "finished"
        self.assertEqual(self.rules.look(), 0, "may be a result that is being saved")
        self.assertEqual(self.rules.look(), 1)
        self.assertEqual(self.orders, [{"pictures": [{"id": "new", "name": "new.png"}], "mode": "upscale_reduce", "drop_original": False,
                                        "album": {"id": "a1", "name": "Wall/papers"}}])
        again = automation.Rules(self.config.file, self.library, self.config.worker)
        self.assertEqual((again.look(), again.look()), (0, 0), "not again after a restart")

    def test_rules_change(self):
        self.api.post("/api/v1/automation/rules", json={"album": "a1", "mode": "upscale"})
        told = self.api.post("/api/v1/automation/rules", json={"album": "a1", "mode": "reduce"}).json()["rules"]
        self.assertEqual([r["mode"] for r in told], ["reduce"], "one for each album")
        self.assertEqual(self.api.post("/api/v1/automation/rules", json={"album": "gone", "mode": "reduce"}).status_code, 400)
        self.assertEqual(self.api.delete(f"/api/v1/automation/rules/{told[0]['id']}").json(), {"rules": []})
        self.library.inside["a1"] = ["new"]
        self.assertEqual((self.rules.look(), self.rules.look()), (0, 0))


if __name__ == "__main__":
    unittest.main()
