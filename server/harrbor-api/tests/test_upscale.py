"""Pictures for Gigapixel go to the PC and come back whole."""

import tempfile
import unittest
from pathlib import Path

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

import upscale


class UpscaleTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name) / "up"
        self.calls, self.got, self.old, self.down = [], [], False, False

        def foto_scale(request):
            if self.down:
                raise httpx.ConnectError("no")
            path = request.url.path
            self.calls.append((request.method, path))
            if self.old:
                return httpx.Response(404, text="Not Found")
            if path.endswith("/picture"):
                return httpx.Response(200, content=b"original") if "/7/" in path else httpx.Response(404, json={"error": "no"})
            if path.endswith("/result"):
                self.got.append(request.read())
                return httpx.Response(200, json={"ok": True}) if self.got[-1] != b"bad" else httpx.Response(400, json={"error": "this is not the finished picture"})
            if path.endswith("/next"):
                return httpx.Response(200, json={"job": {"id": 7}})
            return httpx.Response(200, json={"ok": True, "body": request.read().decode()})

        app = FastAPI()
        app.include_router(upscale.create_upscale_router(upscale.UpscaleConfig(
            require_auth=lambda: None, transport=httpx.MockTransport(foto_scale), folder=self.folder)))
        self.api = TestClient(app)

    def put(self, body, offset, total):
        return self.api.put("/api/v1/upscale/7/result", params={"offset": offset, "total": total}, content=body)

    def test_takes_reads_and_tells(self):
        self.assertEqual(self.api.post("/api/v1/upscale/next").json()["job"]["id"], 7)
        self.assertEqual(self.api.get("/api/v1/upscale/7/picture").content, b"original")
        self.assertEqual(self.api.get("/api/v1/upscale/8/picture").status_code, 404)
        body = self.api.post("/api/v1/upscale/7", json={"note": "Cloud render", "evil": 1}).json()["body"]
        self.assertIn("Cloud render", body)
        self.assertNotIn("evil", body)

    def test_a_result_in_pieces_goes_on_after_a_break(self):
        self.assertEqual(self.put(b"abc", 0, 8).json(), {"offset": 3, "done": False})
        self.assertEqual(self.put(b"xyz", 6, 8).json(), {"offset": 3, "done": False})  # one got lost
        self.assertEqual(self.put(b"defgh", 3, 8).json(), {"offset": 8, "done": True})
        self.assertEqual(self.got, [b"abcdefgh"])
        self.assertEqual(list(self.folder.iterdir()), [])

    def test_what_goes_wrong_is_said(self):
        self.assertEqual(self.put(b"bad", 0, 3).status_code, 400)
        self.assertEqual(list(self.folder.iterdir()), [], "nothing is left behind")
        self.assertEqual(self.put(b"toolong", 0, 3).status_code, 400)
        self.assertEqual(self.put(b"", 0, upscale.MAX_BYTES + 1).status_code, 413)
        self.old = True
        self.assertIn("update", self.api.get("/api/v1/upscale").json()["detail"])
        self.down = True
        self.assertEqual(self.api.get("/api/v1/upscale").status_code, 503)


if __name__ == "__main__":
    unittest.main()
