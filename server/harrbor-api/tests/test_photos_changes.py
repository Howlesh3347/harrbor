"""Deleting, stacks, albums, uploads and Automation: the same steps on Harrbor's own
library and on an Immich that keeps what it is told, or on a real one with
IMMICH_URL and IMMICH_TOKEN.
"""

import io
import json
import os
import random
import tempfile
import unittest
import uuid
from pathlib import Path

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import Image

import photos
from own_library import MARK, OwnLibrary

REAL = os.environ.get("IMMICH_URL")


class FakeImmich:
    def __init__(self):
        self.assets, self.stacks, self.albums, self.tags = {}, {}, {}, {}

    def add(self, width):
        i = str(uuid.uuid4())
        self.assets[i] = {"width": width, "trashed": False, "favourite": False, "stack": None, "tags": []}
        return i

    def told(self, i):
        a = self.assets[i]
        s = a["stack"]
        return {
            "id": i, "type": "IMAGE", "originalFileName": f"{i}.png", "width": a["width"], "height": a["width"], "thumbhash": "x",
            "isFavorite": a["favourite"], "isTrashed": a["trashed"], "localDateTime": "2026-12-31T01:00:00.000Z", "exifInfo": {},
            "tags": [{"value": t} for t in a["tags"]],
            "stack": {"id": s, "primaryAssetId": self.stacks[s], "assetCount": len(self.members(s))} if s else None}

    def members(self, stack):
        return [i for i, a in self.assets.items() if a["stack"] == stack and not a["trashed"]]

    def __call__(self, request):
        path = request.url.path.removeprefix("/api").strip("/").split("/")
        asked = dict(request.url.params)
        body = json.loads(request.content) if "json" in request.headers.get("content-type", "") else {}
        method = request.method
        ok = lambda answer=None: httpx.Response(200, json=answer)  # noqa: E731
        if path[:2] == ["timeline", "buckets"]:
            return ok([{"timeBucket": "2026-12-01"}])
        if path[:2] == ["timeline", "bucket"]:
            rows = []
            for i, a in self.assets.items():
                if a["trashed"] != (asked.get("isTrashed") == "true"):
                    continue
                if asked.get("isFavorite") == "true" and not a["favourite"]:
                    continue
                if "albumId" in asked and i not in self.albums[asked["albumId"]]["assets"]:
                    continue
                if asked.get("withStacked") and a["stack"] and self.stacks[a["stack"]] != i and (
                        "albumId" not in asked or self.stacks[a["stack"]] in self.albums[asked["albumId"]]["assets"]):
                    continue
                rows.append(i)
            n = len(rows)
            return ok({"id": rows, "ratio": [1] * n, "fileCreatedAt": ["2026-12-30T20:00:00.000Z"] * n, "localOffsetHours": [5] * n,
                       "isImage": [True] * n, "isFavorite": [self.assets[i]["favourite"] for i in rows], "thumbhash": ["x"] * n,
                       "duration": [self.assets[i].get("ms") for i in rows],
                       "stack": [[self.assets[i]["stack"], str(len(self.members(self.assets[i]["stack"])))] if self.assets[i]["stack"] else None
                                 for i in rows]})
        if path == ["assets"] and method == "POST":
            file = next(p for p in request.content.split(b"\r\n--") if b'filename="' in p)
            name = file.split(b'filename="')[1].split(b'"')[0].decode()
            data = file.split(b"\r\n\r\n", 1)[1]
            if name.endswith(".txt"):
                return httpx.Response(400)
            for i, a in self.assets.items():
                if a.get("data") == data:
                    return ok({"id": i, "status": "duplicate"})
            new = self.add(30)
            self.assets[new] |= {"data": data, "name": name}
            return httpx.Response(201, json={"id": new, "status": "created"})
        if path == ["search", "metadata"]:
            items = [self.told(i) | {"originalFileName": a.get("name", i)} for i, a in self.assets.items() if not a["trashed"]]
            return ok({"assets": {"items": items, "nextPage": None}})
        if path == ["stacks"] and method == "GET":
            return ok([{"id": s, "primaryAssetId": p, "assets": [self.told(i) for i in self.members(s)]} for s, p in self.stacks.items()])
        if path == ["tags"] and method == "GET":
            return ok([])
        if path == ["assets", "copy"]:
            for a in self.albums.values():
                if body["sourceId"] in a["assets"]:
                    a["assets"].add(body["targetId"])
            return httpx.Response(204)
        if path[0] == "assets" and method == "GET":
            return ok(self.told(path[1])) if path[1] in self.assets else httpx.Response(400)
        if path == ["assets"] and method == "DELETE":
            for i in body["ids"]:
                if body["force"]:
                    del self.assets[i]
                else:
                    self.assets[i]["trashed"] = True
            return httpx.Response(204)
        if path == ["assets"]:
            for i in body["ids"]:
                self.assets[i]["favourite"] = body["isFavorite"]
            return httpx.Response(204)
        if path[0] == "trash":
            for i in body["ids"]:
                self.assets[i]["trashed"] = False
            return ok({"count": len(body["ids"])})
        if path == ["stacks"]:
            ids = set(body["assetIds"])
            for i in body["assetIds"]:
                old = self.assets[i]["stack"]
                if old and self.stacks[old] == i:
                    ids |= set(self.members(old))
            new = str(uuid.uuid4())
            self.stacks[new] = body["assetIds"][0]
            for i in ids:
                self.assets[i]["stack"] = new
            return httpx.Response(201, json={"id": new})
        if path[0] == "stacks":
            stack = path[1]
            if len(path) == 4:
                if self.stacks[stack] == path[3]:
                    return httpx.Response(400)
                self.assets[path[3]]["stack"] = None
            elif method == "GET":
                return ok({"id": stack, "primaryAssetId": self.stacks[stack], "assets": [self.told(i) for i in self.members(stack)]})
            elif method == "PUT":
                if body["primaryAssetId"] not in self.members(stack):
                    return httpx.Response(400)
                self.stacks[stack] = body["primaryAssetId"]
            else:
                for a in self.assets.values():
                    a["stack"] = None if a["stack"] == stack else a["stack"]
            return ok({})
        if path[0] == "albums":
            if len(path) == 1 and method == "GET":
                return ok([{"id": i, "albumName": a["name"], "assetCount": len(a["assets"]), "albumThumbnailAssetId": None}
                           for i, a in self.albums.items() if asked.get("assetId", "") in ["", *a["assets"]]])
            if len(path) == 1:
                new = str(uuid.uuid4())
                self.albums[new] = {"name": body["albumName"], "assets": set(body["assetIds"])}
                return httpx.Response(201, json={"id": new})
            if method == "PATCH":
                self.albums[path[1]]["name"] = body["albumName"]
            elif len(path) == 2:
                del self.albums[path[1]]
            elif method == "PUT":
                self.albums[path[1]]["assets"] |= set(body["ids"])
            else:
                self.albums[path[1]]["assets"] -= set(body["ids"])
            return ok([])
        if path == ["tags"]:
            self.tags[body["tags"][0]] = self.tags.get(body["tags"][0]) or str(uuid.uuid4())
            return ok([{"id": self.tags[body["tags"][0]]}])
        if path[0] == "tags":
            name = next(n for n, i in self.tags.items() if i == path[1])
            for i in body["ids"]:
                self.assets[i]["tags"].append(name)
            return ok([])
        return httpx.Response(500)


class Worker:
    """Notes what Automation is asked for."""

    def __init__(self):
        self.orders, self.states = [], {}

    def order(self, pictures, mode, album=None, drop_original=False):
        self.orders.append((sorted(p["id"] for p in pictures), mode, album and album["name"], drop_original))
        return len(pictures)

    def state(self, picture):
        return self.states.get(picture, "")


class OnImmich(unittest.TestCase):
    real = bool(REAL)

    def open(self, folder):
        self.fake = None if REAL else FakeImmich()
        return photos.ImmichLibrary(
            url=REAL or "http://immich", sign_in=lambda: os.environ.get("IMMICH_TOKEN", "t"), session_file=folder / "s",
            transport=None if REAL else httpx.MockTransport(self.fake))

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder, self.worker = Path(folder.name), Worker()
        self.library = self.open(self.folder)
        app = FastAPI()
        app.include_router(photos.create_photos_router(photos.PhotosConfig(
            require_auth=lambda: None, cache_dir=self.folder / "made", library=self.library, worker=self.worker)))
        self.http = TestClient(app)
        # 40 pixels the original, 80 the enlarged one.
        self.a, self.b, self.c, self.d = (self.add(w) for w in (40, 80, 60, 50))
        self.addCleanup(self.clear)

    def add(self, width):
        if not self.real:
            return self.fake.add(width)
        out = io.BytesIO()
        Image.frombytes("RGB", (width, width), random.randbytes(width * width * 3)).save(out, "PNG")
        made = self.library._send("POST", "/assets", files={"assetData": (f"{width}.png", out.getvalue(), "image/png")}, data={
            "fileCreatedAt": "2026-12-30T20:00:00.000Z", "fileModifiedAt": "2026-12-30T20:00:00.000Z",
            "deviceAssetId": str(uuid.uuid4()), "deviceId": "test"}).json()["id"]
        import time
        for _ in range(60):
            if self.library._send("GET", f"/assets/{made}").json().get("width"):
                break
            time.sleep(0.5)
        return made

    def clear(self):
        if self.real:
            left = [x for x in (self.a, self.b, self.c, self.d) if self.exists(x)]
            self.library._send("DELETE", "/assets", json={"ids": left, "force": True})
            import time
            time.sleep(1)

    def exists(self, picture):
        try:
            self.library._send("GET", f"/assets/{picture}")
            return True
        except Exception:
            return False

    def do(self, path, expect=200, **body):
        answer = self.http.post(f"/api/v1/library/{path}", json=body)
        self.assertEqual(answer.status_code, expect, answer.text)
        return answer.json()

    def shown(self, album=""):
        """What the grid shows: the picture, and how many it stands for."""
        rows = self.http.get("/api/v1/library/pictures", params={"album": album}).json()["pictures"]
        return {r[0]: r[4] for r in rows}

    def versions(self, picture):
        return [v["id"] for v in self.http.get(f"/api/v1/library/pictures/{picture}").json()["stack"]]

    def test_a_stack_goes_and_comes_back_whole(self):
        self.assertEqual(self.do("stacks", pictures=[self.a, self.b, self.c])["top"], self.b, "the largest on top")
        self.assertEqual(self.shown(), {self.b: 3, self.d: 1})
        undo = self.do("trash", pictures=[self.b])
        self.assertEqual(self.shown(), {self.d: 1})
        self.assertEqual(set(self.shown("trash")), {self.a, self.b, self.c})
        self.do("restore", **undo)
        self.assertEqual(self.shown(), {self.b: 3, self.d: 1})

    def test_only_the_one_on_top_goes(self):
        self.do("stacks", pictures=[self.a, self.b, self.c])
        undo = self.do("trash", pictures=[self.b], whole=False)
        shown = self.shown()
        self.assertEqual(sum(shown.values()), 3, "the other two are still there")
        self.assertEqual(len(shown), 2)
        self.do("restore", **undo)
        self.assertEqual(self.shown(), {self.b: 3, self.d: 1})
        self.assertEqual(self.versions(self.b)[0], self.b)

    def test_of_two_only_one_goes(self):
        self.do("stacks", pictures=[self.a, self.b])
        undo = self.do("trash", pictures=[self.b], whole=False)
        self.assertEqual(self.shown(), {self.a: 1, self.c: 1, self.d: 1})
        self.do("restore", **undo)
        self.assertEqual(self.shown(), {self.b: 2, self.c: 1, self.d: 1})

    def test_one_version_taken_out_of_the_trash_is_shown(self):
        self.do("stacks", pictures=[self.a, self.b, self.c])
        self.do("trash", pictures=[self.b])
        self.do("restore", pictures=[self.a])
        self.assertEqual(self.shown(), {self.a: 1, self.d: 1})

    def test_for_good_only_from_the_trash(self):
        self.do("trash", pictures=[self.a])
        self.assertEqual(self.do("delete", pictures=[self.a, self.d])["deleted"], 1)
        self.assertIn(self.d, self.shown())
        if not self.real:  # a moment later there
            self.assertNotIn(self.a, self.shown("trash"))

    def test_stacks_change(self):
        self.do("stacks", pictures=[self.a, self.b])
        self.do("stacks", pictures=[self.b, self.c])
        self.assertEqual(self.shown(), {self.b: 3, self.d: 1}, "joined")
        self.do(f"pictures/{self.a}/top")
        self.assertEqual(self.versions(self.a)[0], self.a)
        self.do(f"pictures/{self.a}/unstack", whole=False)
        self.assertEqual(sorted(self.shown().values()), [1, 1, 2])
        self.do(f"pictures/{self.b}/unstack")
        self.assertEqual(sorted(self.shown().values()), [1, 1, 1, 1])
        self.do("stacks", expect=400, pictures=[self.a])

    def test_albums(self):
        self.do("stacks", pictures=[self.a, self.b])
        album = self.do("albums", name=" Scenes ", pictures=[self.b])["id"]
        self.assertEqual(self.shown(album), {self.b: 2}, "with all versions")
        self.do(f"albums/{album}/pictures", pictures=[self.c])
        self.do(f"albums/{album}/pictures", pictures=[self.b], on=False)
        self.assertEqual(self.shown(album), {self.c: 1})
        self.assertEqual(self.http.put(f"/api/v1/library/albums/{album}", json={"name": "Other"}).status_code, 200)
        names = lambda: [a["name"] for a in self.http.get("/api/v1/library/albums").json()["albums"]]  # noqa: E731
        self.assertIn("Other", names())
        self.http.delete(f"/api/v1/library/albums/{album}")
        self.assertNotIn("Other", names())
        self.assertIn(self.c, self.shown(), "the pictures stay")
        self.do("albums", expect=400, name=" ")

    def test_favourites(self):
        self.do("favourite", pictures=[self.c])
        self.assertEqual(self.shown("favourites"), {self.c: 1})
        self.assertTrue(self.http.get(f"/api/v1/library/pictures/{self.c}").json()["favourite"])
        self.do("favourite", pictures=[self.c], on=False)
        self.assertEqual(self.shown("favourites"), {})

    def test_automation_gets_the_right_version(self):
        self.do("stacks", pictures=[self.a, self.b])
        self.do("work", pictures=[self.b], mode="upscale_reduce", name="A/B")
        self.do("work", pictures=[self.b], mode="reduce")
        self.do("work", pictures=[self.b], mode="upscale", whole=False)
        self.do("work", pictures=[self.b, self.c], mode="reduce", name="a/b", drop_original=True)
        self.assertEqual(self.worker.orders, [
            ([self.a], "upscale_reduce", "A/B", False), ([self.b], "reduce", None, False), ([self.b], "upscale", None, False),
            (sorted([self.b, self.c]), "reduce", "A/B", True)], "the original is enlarged, the large one made smaller")
        self.assertEqual([a["name"] for a in self.library.albums()].count("A/B"), 1, "made once")
        self.worker.states[self.b] = "failed"
        about = lambda p: self.http.get(f"/api/v1/library/pictures/{p}").json()["work"]  # noqa: E731
        self.assertEqual((about(self.b), about(self.a)), ("Failed", ""))
        self.do("work", expect=400, pictures=[self.b], mode="save")
        self.do("trash", expect=400)

    def upload(self, name, data, expect=200, **done):
        started = self.http.post("/api/v1/library/uploads", json={"name": name, "size": len(data), "modified": 1798700000}).json()["id"]
        path = f"/api/v1/library/uploads/{started}"
        half = len(data) // 2
        self.assertEqual(self.http.put(path, params={"offset": 0}, content=data[:half]).json()["at"], half)
        self.assertEqual(self.http.post(f"{path}/done", json={}).status_code, 409, "not complete")
        self.assertEqual(self.http.put(path, params={"offset": 0}, content=data[:half]).status_code, 409, "that piece is there")
        self.assertEqual(self.http.get(path).json()["at"], half)
        self.assertEqual(self.http.put(path, params={"offset": half}, content=data[half:] + b"more").status_code, 413)
        self.assertEqual(self.http.put(path, params={"offset": half}, content=data[half:]).json()["at"], len(data))
        answer = self.http.post(f"{path}/done", json=done)
        self.assertEqual(answer.status_code, expect, answer.text)
        return answer.json()

    def test_uploads(self):
        out = io.BytesIO()
        Image.frombytes("RGB", (70, 70), random.randbytes(70 * 70 * 3)).save(out, "PNG")
        album = self.do("albums", name="New", pictures=[])["id"]
        told = self.upload("../a blue door.png", out.getvalue(), album=album, mode="upscale")
        self.e = told["picture"]
        self.addCleanup(lambda: self.real and self.exists(self.e) and self.library._send("DELETE", "/assets", json={"ids": [self.e], "force": True}))
        self.assertTrue(told["new"])
        self.assertEqual(self.shown(album), {self.e: 1})
        self.assertEqual(self.worker.orders, [([self.e], "upscale", "New", False)])
        self.assertIn(self.e, self.found("blue door"))
        self.do("trash", pictures=[self.e])
        again = self.upload("same.png", out.getvalue())
        self.assertEqual((again["picture"], again["new"]), (self.e, False), "the same file is not there twice")
        self.assertIn(self.e, self.shown(), "and out of the trash again")
        self.upload("notes.txt", b"not a picture at all", expect=415)
        self.http.delete(f"/api/v1/library/albums/{album}")

    def found(self, words):
        return [r[0] for r in self.http.get("/api/v1/library/search", params={"q": words}).json()["pictures"]]

    def test_search(self):
        self.do("stacks", pictures=[self.a, self.b])
        album = self.do("albums", name="Red Lanterns", pictures=[self.b])["id"]
        self.assertEqual(self.found("lanterns RED"), [self.b], "a stack once")
        self.assertEqual(self.found("lanterns blue"), [])
        self.assertEqual(set(self.found("december 2026")), {self.b, self.c, self.d})
        self.assertEqual(self.found("  "), [])
        self.http.delete(f"/api/v1/library/albums/{album}")

    def test_what_the_worker_needs(self):
        self.assertTrue(self.library.there(self.a))
        self.assertFalse(self.library.there(str(uuid.uuid4())))
        album = self.do("albums", name="Both", pictures=[self.a])["id"]
        self.library.copy_albums(self.a, self.d)
        self.assertEqual(set(self.shown(album)), {self.a, self.d})
        self.assertEqual(self.library.stack([self.a, self.b], self.a), self.a, "the finished one on top, whatever its size")
        self.assertEqual(self.versions(self.a), [self.a, self.b])
        self.library.trash([self.b], False)
        self.assertFalse(self.library.there(self.b))
        self.http.delete(f"/api/v1/library/albums/{album}")


class OnOwn(OnImmich):
    real = False

    def open(self, folder):
        (folder / "drive").mkdir()
        (folder / "drive" / MARK).touch()
        library = OwnLibrary(folder=folder / "drive", data=folder / "data", timezone="Asia/Karachi")
        self.addCleanup(library.close)
        return library

    def add(self, width):
        out = io.BytesIO()
        Image.frombytes("RGB", (width, width), random.randbytes(width * width * 3)).save(out, "PNG")
        file = self.folder / "new"
        file.write_bytes(out.getvalue())
        return self.library.add(file, f"{width}.png", 1798660800)[0]


if __name__ == "__main__":
    unittest.main()
