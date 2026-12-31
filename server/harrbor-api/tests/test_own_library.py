"""The library: files on Drive, dates, videos, and what the worker needs of it."""

import io
import os
import random
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

import httpx
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from PIL import Image

import worker
from own_library import MARK, OwnLibrary


def picture(width, height, kind="PNG", **more):
    out = io.BytesIO()
    Image.frombytes("RGB", (width, height), random.randbytes(width * height * 3)).save(out, kind, **more)
    return out.getvalue()


class Base(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.drive = self.folder / "drive"
        self.drive.mkdir()
        (self.drive / MARK).touch()
        self.library = OwnLibrary(folder=self.drive, data=self.folder / "data", timezone="Asia/Karachi")
        self.addCleanup(self.library.close)

    def add(self, data, name="a.png", when=1798660800, **more):
        file = self.folder / "new"
        file.write_bytes(data)
        return self.library.add(file, name, when, **more)

    def files(self):
        return sorted(str(p.relative_to(self.drive)) for p in self.drive.rglob("*") if p.is_file() and p.name != MARK)


class Files(Base):
    def test_ordinary_files_by_month(self):
        data = picture(60, 40)
        one, new = self.add(data, 'x/y: "a".png')  # 30 December 20:00 UTC, already the 31st in Karachi
        self.assertTrue(new)
        self.assertEqual(self.files(), ["2026/12/x_y_ _a_.png"])
        self.assertEqual((self.drive / self.files()[0]).read_bytes(), data)
        two, _ = self.add(picture(61, 40), 'x/y: "a".png')
        self.assertEqual(self.files(), ["2026/12/x_y_ _a_ (2).png", "2026/12/x_y_ _a_.png"])
        rows = self.library.pictures(None)
        self.assertEqual({r[0] for r in rows}, {one, two})
        self.assertEqual(rows[0][1:4], [1.5250, 1798660800 + 5 * 3600, 0], "local time")
        self.library.trash([one], True)
        self.assertEqual(len(self.files()), 2, "the trash keeps the file")
        self.library.delete([one])
        self.assertEqual(len(self.files()), 1)

    def test_the_date_of_the_camera_and_of_another_picture(self):
        exif = Image.Exif()
        exif[0x010F], exif[0x0110], exif[0x0112] = "Canon", "R5", 6
        exif.get_ifd(0x8769)[0x9003] = "2024:03:05 07:08:09"
        one, _ = self.add(picture(60, 40, "JPEG", exif=exif), "p.jpg")
        self.assertEqual(self.files(), ["2024/03/p.jpg"])
        about = self.library.picture(one)
        self.assertEqual((about["width"], about["height"], about["camera"]), (40, 60, "Canon R5"), "upright")
        two, _ = self.add(picture(80, 120), "p-Upscaled.png", like=one)
        self.assertEqual(self.library.picture(two)["when"], about["when"])
        with Image.open(io.BytesIO(self.library.screen(one)[0])) as preview:
            self.assertEqual(preview.size, (40, 60))

    def test_nothing_is_written_when_drive_is_not_there(self):
        one, _ = self.add(picture(50, 50))
        (self.drive / MARK).unlink()
        with self.assertRaises(HTTPException) as told:
            self.add(picture(51, 50), "b.png")
        self.assertEqual(told.exception.status_code, 503)
        self.assertEqual(self.files(), ["2026/12/a.png"])
        self.library.trash([one], True)
        with self.assertRaises(HTTPException):
            self.library.delete([one])
        self.assertEqual(len(self.library.pictures("trash")), 1, "not forgotten while its file cannot be removed")

    def test_what_is_no_picture_is_refused(self):
        for name in ("a.txt", "a.png", "a.mp4"):
            with self.assertRaises(HTTPException) as told:
                self.add(b"not a picture at all", name)
            self.assertEqual(told.exception.status_code, 415)
        whole = picture(90, 90)
        with self.assertRaises(HTTPException):
            self.add(whole[: len(whole) // 3], "cut.png")
        self.assertEqual(self.files(), [])

    def test_the_trash_empties_after_a_month(self):
        old, new = self.add(picture(50, 50))[0], self.add(picture(51, 50), "b.png")[0]
        self.library.trash([old, new], True)
        self.library.change(("UPDATE pictures SET trashed = ? WHERE id = ?", (time.time() - 31 * 86400, old)))
        self.assertEqual(self.library.empty_old_trash(), 1)
        self.assertEqual([r[0] for r in self.library.pictures("trash")], [new])

    def test_a_part_of_a_file(self):
        data = picture(50, 50)
        one, _ = self.add(data)
        for asked, status, expect, told in (
            (None, 200, data, None), ("bytes=0-9", 206, data[:10], f"bytes 0-9/{len(data)}"), ("bytes=100-", 206, data[100:], None),
            ("bytes=-5", 206, data[-5:], None), (f"bytes=0-{len(data) * 2}", 206, data, None), (f"bytes={len(data)}-", 416, b"", f"bytes */{len(data)}"),
            ("nonsense", 200, data, None)):
            got, headers, body = self.library.original(one, asked)
            self.assertEqual((got, b"".join(body)), (status, expect), asked)
            if told:
                self.assertEqual(headers["content-range"], told)

    def test_a_preview_that_is_gone_is_made_again(self):
        one, _ = self.add(picture(50, 50))
        shutil.rmtree(self.folder / "data" / "previews")
        self.assertTrue(self.library.small(one)[0])

    @unittest.skipUnless(shutil.which("ffmpeg"), "needs ffmpeg")
    def test_videos(self):
        file = self.folder / "clip.mp4"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=10:duration=4", "-pix_fmt", "yuv420p",
                        "-metadata", "creation_time=2025-06-01T22:00:00Z", str(file)], check=True)
        one, _ = self.add(file.read_bytes(), "clip.mp4")
        row = self.library.pictures(None)[0]
        self.assertEqual((row[1], row[3], row[7]), (1.7778, 1, 4))
        self.assertEqual(self.files(), ["2025/06/clip.mp4"], "2 June, 3 o'clock in Karachi")
        self.assertEqual(self.library.playback(one, None)[1]["content-type"], "video/mp4")
        with Image.open(io.BytesIO(self.library.screen(one)[0])) as preview:
            self.assertEqual(preview.size, (320, 180))


class ForTheWorker(Base):
    def setUp(self):
        super().setUp()
        self.token = self.folder / "worker" / "token"
        self.got = []

        async def answers(request):
            self.got.append((request.method, request.url.path, request.headers.get("x-harrbor-token"), await request.aread()))
            good = request.headers.get("x-harrbor-token") == "hp_good"
            return httpx.Response(200 if good else 401, json={"ok": good})

        app = FastAPI()
        app.include_router(worker.create_worker_router(worker.WorkerConfig(
            library=self.library, token_file=self.token, transport=httpx.MockTransport(answers))))
        self.http = TestClient(app)
        self.key = {"X-Worker-Token": self.token.read_text()}

    def test_only_with_its_token(self):
        self.assertEqual(oct(os.stat(self.token).st_mode & 0o777), "0o600")
        self.assertEqual(worker.token_of(self.token), self.key["X-Worker-Token"], "the same after a restart")
        for headers in ({}, {"X-Worker-Token": "wrong"}):
            self.assertEqual(self.http.get("/api/v1/worker/albums", headers=headers).status_code, 401)

    def test_a_picture_there_and_back(self):
        ask = lambda method, path, **more: self.http.request(method, f"/api/v1/worker/{path}", headers=self.key, **more)  # noqa: E731
        small, large = picture(40, 40), picture(80, 80)
        one = ask("PUT", "pictures", params={"name": "a.png"}, content=small).json()
        self.assertTrue(one["new"])
        album = self.library.add_album("Scenes", [one["id"]])
        self.assertEqual(ask("GET", "albums").json(), {"albums": [{"id": album, "name": "Scenes"}]})
        two = ask("PUT", "pictures", params={"name": "a-Upscaled.png", "like": one["id"]}, content=large).json()
        ask("POST", f"pictures/{one['id']}/albums", json={"pictures": [two["id"]]})
        ask("POST", "stacks", json={"pictures": [two["id"], one["id"]]})
        self.assertEqual([(r[0], r[4]) for r in self.library.pictures(album)], [(two["id"], 2)])
        self.assertEqual(ask("GET", f"pictures/{two['id']}/file").content, large)
        self.assertEqual(ask("GET", f"pictures/{one['id']}/small").status_code, 200)
        ask("POST", "trash", json={"pictures": [one["id"]]})
        self.assertEqual((ask("GET", f"pictures/{one['id']}").json(), ask("GET", f"pictures/{two['id']}").json()), ({"there": False}, {"there": True}))

    def test_the_browser_extension(self):
        post = lambda token, **more: self.http.post("/api/ext/capture", headers=token, content=b"picture", **more)  # noqa: E731
        self.assertEqual(post({}).status_code, 401)
        self.assertEqual(self.got, [])
        self.assertEqual(post({"X-Harrbor-Token": "hp_bad"}).status_code, 401)
        self.assertEqual([g[1] for g in self.got], ["/api/ext/ping"], "the picture is not taken")
        self.assertEqual(post({"X-Foto-Scale-Token": "hp_good"}).status_code, 200, "the extension from before")
        self.assertEqual(self.got[-1], ("POST", "/api/ext/capture", "hp_good", b"picture"))
        self.assertEqual(self.http.get("/api/ext/settings", headers={"X-Harrbor-Token": "hp_good"}).status_code, 404)


if __name__ == "__main__":
    unittest.main()
