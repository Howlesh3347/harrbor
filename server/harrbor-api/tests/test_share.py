"""Pictures shared from the phone reach Foto Scale whole."""

import unittest
from unittest import mock

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

import share


class ShareTests(unittest.TestCase):
    def setUp(self):
        self.ready, self.down, self.got, self.log = True, False, [], []
        self.direct = {"choice": "save", "album": "last"}
        self.choices = [{"id": "save", "title": "Save", "about": ""}]

        def foto_scale(request):
            if self.down:
                raise httpx.ConnectError("no")
            path = request.url.path
            if path == "/api/status":
                return httpx.Response(200, json={"immich_ready": self.ready})
            if path == "/api/albums":
                return httpx.Response(200, json={"albums": [{"id": "a1", "name": "Trips", "count": 2}], "error": None})
            if path == "/api/choices":
                return httpx.Response(200, json={"share": self.choices, "direct": self.direct}) if self.choices else httpx.Response(404)
            self.got.append(request.read())
            if b"delete" in self.got[-1]:
                return httpx.Response(400, json={"error": "no"})
            return httpx.Response(201, json={"ok": True, "job": 7})

        app = FastAPI()
        app.include_router(share.create_share_router(share.ShareConfig(
            require_auth=lambda: None, log_event=lambda *a: self.log.append(a), transport=httpx.MockTransport(foto_scale))))
        self.api = TestClient(app)

    def test_says_what_can_be_chosen(self):
        self.assertEqual(self.api.get("/api/v1/share").json(), {
            "ready": True, "problem": "", "choices": self.choices, "direct": self.direct, "albums": [{"id": "a1", "name": "Trips"}]})
        self.choices = None
        self.assertEqual([c["id"] for c in self.api.get("/api/v1/share").json()["choices"]], ["send", "process"])
        self.ready = False
        self.assertIn("needs a key", self.api.get("/api/v1/share").json()["problem"])
        self.down = True
        self.assertFalse(self.api.get("/api/v1/share").json()["ready"])

    def test_picture_arrives_whole(self):
        body = bytes(range(256)) * 40_000  # past what stays in memory
        reply = self.api.post("/api/v1/share/pictures", params={"name": "a/b\n.jpg", "mode": "process", "album": "a1"}, content=body)
        self.assertEqual((reply.status_code, reply.json()), (201, {"job": 7}))
        self.assertIn(body, self.got[0])
        for part in (b'name="mode"\r\n\r\nprocess', b'name="album"\r\n\r\na1', b"a_b_.jpg"):
            self.assertIn(part, self.got[0])

    def test_refuses_what_makes_no_sense(self):
        post = lambda body=b"x", **p: self.api.post("/api/v1/share/pictures", params={"name": "a", "mode": "send", **p}, content=body)  # noqa: E731
        self.assertEqual(post(mode="../x").status_code, 400)
        self.assertEqual(self.got, [])
        self.assertEqual(post(mode="delete").status_code, 400)
        self.got.clear()
        self.assertEqual(post(b"").status_code, 400)
        with mock.patch.object(share, "MAX_BYTES", 3):
            self.assertEqual(post(b"1234").status_code, 413)
        self.down = True
        self.assertEqual(post().status_code, 503)
        self.assertEqual(self.got, [])

    def test_opening_report_is_numbers_only(self):
        good = {"frames": 300, "late": 2, "slowest_ms": 21, "build_ms": 1, "raster_ms": 4, "hz": 165, "device": "<b>",
                "waited_ms": 180, "stops": [[640, 21, 1, 19]]}
        self.assertEqual(self.api.post("/api/v1/app/opening", json=good).status_code, 200)
        self.assertIn("300 pictures at 165 Hz, 2 late", self.log[0][2])
        self.assertIn("began after 180 ms. Longest stops: 21 ms at 640 (build 1, draw 19)", self.log[0][2])
        self.assertNotIn("<b>", self.log[0][2])
        self.assertEqual(self.api.post("/api/v1/app/opening", json={**good, "stops": [["<b>"]]}).status_code, 400)
        self.assertEqual(self.api.post("/api/v1/app/opening", json={**good, "late": "many"}).status_code, 400)


if __name__ == "__main__":
    unittest.main()
