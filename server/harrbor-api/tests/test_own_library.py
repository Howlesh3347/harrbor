"""Harrbor's own library: files on Drive, dates, videos, and taking over from Immich."""

import base64
import hashlib
import io
import os
import random
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from PIL import Image

import library_copy
import worker
from own_library import MARK, OwnLibrary
from tests.test_photos_changes import FakeImmich

import httpx
import photos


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


class RealImmich(FakeImmich):
    """With files, and what is asked for the copy."""

    def add(self, width, name="p.png", when="2026-12-30T20:00:00.000Z"):
        i = super().add(width)
        data = picture(width, width)
        self.assets[i] |= {"data": data, "name": name, "sha1": hashlib.sha1(data).digest(), "at": when}
        return i

    def told(self, i):
        a = self.assets[i]
        return super().told(i) | {
            "originalFileName": a["name"], "checksum": base64.b64encode(a["sha1"]).decode(), "createdAt": "2026-12-30T20:01:00.000Z",
            "exifInfo": {"fileSizeInByte": len(a["data"]), "make": "Canon", "model": "R5", "city": "Lahore", "country": "Pakistan"}}

    def __call__(self, request):
        path = request.url.path.removeprefix("/api").strip("/").split("/")
        ok = lambda answer: httpx.Response(200, json=answer)  # noqa: E731
        if path[-1] == "original":
            return httpx.Response(200, content=self.assets[path[1]]["data"])
        if path == ["search", "metadata"]:
            import json
            asked = json.loads(request.content)
            ids = [i for i, a in self.assets.items() if asked.get("withDeleted") or not a["trashed"]]
            if "albumIds" in asked:
                ids = [i for i in ids if i in self.albums[asked["albumIds"][0]]["assets"]]
            if "tagIds" in asked:
                name = next(n for n, t in self.tags.items() if t == asked["tagIds"][0])
                ids = [i for i in ids if name in self.assets[i]["tags"]]
            return ok({"assets": {"items": [self.told(i) for i in ids], "nextPage": None}})
        if path == ["albums"] and request.method == "GET":
            answer = super().__call__(request).json()
            for a in answer:
                inside = self.albums[a["id"]]["assets"]
                a |= {"createdAt": "2026-12-30T20:00:00.000Z", "assetCount": sum(not self.assets[i]["trashed"] for i in inside if i in self.assets)}
            return ok(answer)
        if path == ["tags"] and request.method == "GET":
            return ok([{"id": i, "value": n} for n, i in self.tags.items()])
        return super().__call__(request)


class TakingOver(Base):
    def setUp(self):
        super().setUp()
        self.fake = RealImmich()
        self.immich = photos.ImmichLibrary(url="http://immich", sign_in=lambda: "t", session_file=self.folder / "s",
                                           transport=httpx.MockTransport(self.fake))
        self.copy = library_copy.Copy(self.immich, self.library)
        self.a, self.b, self.c, self.d = (self.fake.add(w) for w in (40, 80, 60, 50))
        self.immich.stack([self.a, self.b])
        self.album = self.immich.add_album("Scenes", [self.b])
        self.immich.favourite([self.c], True)
        self.immich.trash([self.d], True)
        self.fake.tags |= {"Mine": "t1", "Foto Scale/Finished": "t2"}
        self.fake.assets[self.a]["tags"] = ["Mine", "Foto Scale/Finished"]
        self.lower = self.immich.add_album("Lower", [])
        self.fake.albums[self.lower]["assets"] = {self.a, self.d}  # below another one, and in the trash

    def same(self):
        return library_copy.compare(self.immich, self.library)

    def test_everything_is_the_same(self):
        self.assertEqual(self.copy.run(), 4)
        self.assertEqual(self.same(), [])
        self.assertEqual(sorted(self.library.pictures(None)), sorted(self.immich.pictures(None)))  # all taken in the same second
        self.assertEqual(self.library.picture(self.a)["tags"], ["Mine"])
        self.assertEqual([r[0] for r in self.library.pictures(self.lower)], [self.a])
        self.library.restore([self.d], [])
        self.assertEqual({r[0] for r in self.library.pictures(self.lower)}, {self.a, self.d}, "back in its album")
        self.assertEqual(len(self.files()), 4)
        self.assertEqual({(self.drive / f).read_bytes() for f in self.files()}, {a["data"] for a in self.fake.assets.values()})
        self.assertEqual(self.copy.run(), 0, "nothing twice")

    def test_the_shape_is_rounded_more_by_immich(self):
        self.copy.run()
        shape = lambda ratio: self.library.change(("UPDATE pictures SET width = 10000, height = ? WHERE id = ?", (ratio, self.c)))  # noqa: E731
        shape(9996)
        self.assertFalse([d for d in self.same() if d.startswith("Photos")], "1.0004 is as good as 1")
        shape(9000)
        self.assertTrue([d for d in self.same() if d.startswith("Photos")])

    def test_it_follows(self):
        self.copy.run()
        self.immich.unstack(self.b, False)
        self.immich.restore([self.d], [])
        self.immich.rename_album(self.album, "Other")
        self.immich.put_in_album(self.album, [self.c], True)
        self.immich.favourite([self.c], False)
        self.immich.trash([self.a], True)
        self.immich.delete([self.a])
        new = self.fake.add(33, "new.png")
        self.assertTrue(self.same(), "it notices")
        self.assertEqual(self.copy.run(), 1)
        self.assertEqual(self.same(), [])
        self.assertIn(new, [r[0] for r in self.library.pictures(None)])
        self.assertEqual(len(self.files()), 4, "and the file of the deleted one is gone")

    def test_a_file_that_did_not_arrive_whole_is_not_taken(self):
        self.fake.assets[self.c]["sha1"] = b"0" * 20
        with self.assertRaises(OSError):
            self.copy.run()
        self.assertNotIn(self.c, [p["id"] for p in self.library.ask("SELECT id FROM pictures")])

    def test_an_immich_that_lost_its_pictures_changes_nothing(self):
        for _ in range(30):
            self.fake.add(20)
        self.copy.run()
        self.fake.assets.clear()
        self.fake.stacks.clear()
        with self.assertRaises(HTTPException):
            self.copy.run()
        self.assertEqual(len(self.files()), 34)

    def test_which_is_in_use(self):
        used = library_copy.InUse(self.folder / "in-use", {"own": self.library, "immich": self.immich})
        self.assertEqual(used.name, "immich")
        self.assertEqual(len(used.pictures(None)), 2)
        self.assertEqual(self.library.pictures(None), [])
        used.use("own")
        self.assertEqual((used.name, used.pictures(None)), ("own", []))
        (self.folder / "in-use").write_text("nonsense")
        self.assertEqual(used.name, "immich")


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
