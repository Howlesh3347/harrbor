"""Notifications on the phone: pictures and updates."""

import time
import unittest

import httpx
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

import news


def job(i, state, mode="upscale", **more):
    return {"id": i, "state": state, "mode": mode, "filename": f"{i}.png", "album_name": None, "error": "",
            "finished": None, "updated": 0, **more}


def release(tag, **more):
    apk = f"harrbor-{tag}-android-universal.apk"
    return {"tag_name": tag, "assets": [
        {"name": apk, "browser_download_url": f"https://x/{tag}/{apk}"},
        {"name": "SHA256SUMS.txt", "browser_download_url": f"https://x/{tag}/sums"}], **more}


class NewsTests(unittest.TestCase):
    def setUp(self):
        self.state = {}
        self.jobs, self.releases, self.down, self.asked, self.now = [], [], False, 0, 0.0
        self.apps = {"apps": [{"urn": "a:s", "name": "A", "update": "2.0"}, {"urn": "b:s", "name": "B", "update": ""}]}

        def answer(request):
            if self.down:
                raise httpx.ConnectError("no")
            if request.url.host == "api.github.com":
                self.asked += 1
                return httpx.Response(200, json=self.releases)
            if request.url.path.endswith("/sums"):
                tag = request.url.path.split("/")[1]
                return httpx.Response(200, text=f"AB12  harrbor-{tag}-android-universal.apk\ncd34  harrbor-{tag}-windows-x64.zip\n")
            if request.url.path == "/api/jobs/1/thumb":
                return httpx.Response(200, content=b"jpg")
            if request.url.path.endswith("/thumb"):
                return httpx.Response(404)
            return httpx.Response(200, json={"jobs": self.jobs, **self.state})

        def apps():
            if isinstance(self.apps, Exception):
                raise self.apps
            return self.apps

        app = FastAPI()
        app.include_router(news.create_news_router(news.NewsConfig(
            require_auth=lambda: None, installed_apps=apps, transport=httpx.MockTransport(answer), clock=lambda: self.now)))
        self.api = TestClient(app)

    def test_pictures_you_follow_and_those_just_done(self):
        self.jobs = [job(1, "waiting"), job(2, "finished", finished=200), job(3, "finished", finished=50),
                     job(4, "failed", updated=300, error="Too large"), job(5, "finished", "save", finished=400)]
        ask = lambda **p: {p["id"]: p["state"] for p in self.api.get("/api/v1/news/pictures", params=p).json()["pictures"]}  # noqa: E731
        self.assertEqual(ask(ids="1,9,x"), {1: "waiting", 9: "gone"})
        self.assertEqual(ask(since=100), {2: "finished", 4: "failed"})
        self.assertEqual(ask(ids="5"), {5: "finished"})
        self.down = True
        self.assertEqual(self.api.get("/api/v1/news/pictures").status_code, 503)

    def test_what_is_left(self):
        left = lambda: self.api.get("/api/v1/news/pictures").json()["left"]  # noqa: E731
        self.assertEqual(left(), {"waiting": 0, "gigapixel": 0, "still": 0, "hours": 0, "paused": False}, "an older Foto Scale")
        self.state = {"counts": {"waiting": 99, "upscaling": 4}, "progress": time.time() - 7200, "remind_hours": 3, "paused": True}
        got = left()
        self.assertAlmostEqual(got.pop("still"), 7200, delta=5)
        self.assertEqual(got, {"waiting": 99, "gigapixel": 4, "hours": 3, "paused": True})

    def test_preview(self):
        self.assertEqual(self.api.get("/api/v1/news/pictures/1/preview").content, b"jpg")
        self.assertEqual(self.api.get("/api/v1/news/pictures/2/preview").status_code, 404)

    def test_updates(self):
        self.releases = [release("v0.9.0"), release("v0.20.0", prerelease=True), release("v0.19.0"), {"tag_name": "v1.0.0", "assets": []}]
        got = self.api.get("/api/v1/news/updates").json()
        self.assertEqual(got["harrbor"], {"version": "0.19.0", "sha256": "ab12",
                                          "url": "https://x/v0.19.0/harrbor-v0.19.0-android-universal.apk"})
        self.assertEqual(got["apps"], [{"urn": "a:s", "name": "A", "version": "2.0"}])
        self.api.get("/api/v1/news/updates")
        self.assertEqual(self.asked, 1, "GitHub is asked once in a while")
        self.now, self.down, self.apps = 1e6, True, HTTPException(status_code=409)
        got = self.api.get("/api/v1/news/updates").json()
        self.assertEqual((got["harrbor"]["version"], got["apps"]), ("0.19.0", []))


if __name__ == "__main__":
    unittest.main()
