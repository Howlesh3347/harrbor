"""Pictures for Harrbor's Photos, from a library that is made up here."""

import io
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from PIL import Image

import photos

A, B, C, ALBUM = (f"00000000-0000-4000-8000-00000000000{n}" for n in (1, 2, 3, 9))


def png(width, height):
    out = io.BytesIO()
    Image.new("RGB", (width, height), (200, 80, 40)).save(out, "PNG")
    return out.getvalue()


class Shelf:
    """Three things: a picture with another version, and a video."""

    def __init__(self):
        self.asked, self.down, self.raw = [], False, False

    def note(self, what, which=None):
        if self.down:
            raise HTTPException(status_code=503, detail="Not reachable")
        self.asked.append((what, which))

    def pictures(self, album):
        self.note("pictures", album)
        return [[i, 0.75, 1798678800, int(i == C), 2 if i == A else 1, False, "x", 4 if i == C else 0] for i in (A, B, C)]

    def albums(self):
        self.note("albums")
        return [{"id": ALBUM, "name": "Scenes", "count": 2, "cover": A}]

    def picture(self, picture):
        self.note("picture", picture)
        if picture != A:
            raise HTTPException(status_code=404, detail="Gone")
        return {"id": A, "name": "1.png", "video": False, "width": 4500, "height": 6000, "bytes": 5, "version": "x", "when": 1798678800,
                "albums": ["Scenes"], "stack": [{"id": A}, {"id": B}]}

    def small(self, picture):
        self.note("small", picture)
        return png(960, 1440), "image/png"

    def screen(self, picture):
        self.note("screen", picture)
        return png(960, 1440), "image/png"

    def original(self, picture, part=None):
        self.note("original", picture)
        return 200, {"content-type": "image/png"}, iter([b"not a picture" if self.raw else png(4500, 6000)])


class PhotosTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = Path(folder.name)
        self.shelf = Shelf()
        self.api = self.client()

    def client(self, **more):
        app = FastAPI()
        app.include_router(photos.create_photos_router(photos.PhotosConfig(
            require_auth=lambda: None, cache_dir=self.dir / "made",
            library=self.shelf, **more)))
        return TestClient(app)

    def test_the_whole_list_newest_first_and_only_when_it_changed(self):
        answer = self.api.get("/api/v1/library/pictures")
        rows = answer.json()["pictures"]
        self.assertEqual([r[0] for r in rows], [A, B, C])
        self.assertEqual(rows[0][1:6], [0.75, 1798678800, 0, 2, False])  # 31 December, 01:00 there
        self.assertEqual((rows[2][3], rows[2][7], rows[0][7]), (1, 4, 0))
        for tag in (answer.headers["etag"], "W/" + answer.headers["etag"]):
            self.assertEqual(self.api.get("/api/v1/library/pictures", headers={"if-none-match": tag}).status_code, 304)
        self.api.get("/api/v1/library/pictures", params={"album": ALBUM})
        self.assertEqual(self.shelf.asked[-1], ("pictures", ALBUM))

    def test_a_picture_with_its_stack(self):
        told = self.api.get(f"/api/v1/library/pictures/{A}").json()
        self.assertEqual([p["id"] for p in told["stack"]], [A, B])
        self.assertEqual((told["albums"], told["width"]), (["Scenes"], 4500))

    def test_sizes_are_made_once(self):
        for size, edge in (("tile", photos.TILE), ("large", photos.LARGE)):
            for _ in range(2):
                answer = self.api.get(f"/api/v1/library/pictures/{A}/{size}?v=1")
                self.assertEqual(max(Image.open(io.BytesIO(answer.content)).size), edge)
                self.assertIn("immutable", answer.headers["cache-control"])
        self.assertEqual(len([w for w, _ in self.shelf.asked if w != "pictures"]), 2)
        self.api.get(f"/api/v1/library/pictures/{A}/tile?v=2")
        self.assertEqual(len(list((self.dir / "made" / str(photos.TILE)).iterdir())), 2, "a changed picture is made again")

    def test_new_pictures_are_ready_ahead(self):
        with mock.patch.object(photos.time, "sleep", side_effect=lambda s: threading.Event().wait(0.01)):
            self.client(ahead_every=60)
            for _ in range(200):
                if len(list((self.dir / "made").rglob("*.webp"))) == 5:
                    break
                threading.Event().wait(0.02)
        self.assertEqual(len(list((self.dir / "made").rglob("*.webp"))), 5, "two pictures and a video: no large one of the video")

    def test_a_kind_that_cannot_be_read_here(self):
        self.shelf.raw = True
        self.assertEqual(Image.open(io.BytesIO(self.api.get(f"/api/v1/library/pictures/{A}/large").content)).size, (960, 1440))

    def test_every_pixel_in_parts(self):
        sizes = []
        for column, row in ((0, 0), (4, 5)):
            answer = self.api.get(f"/api/v1/library/pictures/{A}/part/{column}/{row}?v=1")
            sizes.append(Image.open(io.BytesIO(answer.content)).size)
        self.assertEqual(sizes, [(1024, 1024), (4500 - 4096, 6000 - 5120)])
        self.assertEqual(self.api.get(f"/api/v1/library/pictures/{A}/part/9/9?v=1").status_code, 404)
        self.assertEqual(len([w for w, _ in self.shelf.asked if w == "original"]), 1, "cut once")

    def test_a_jpeg_for_sharing(self):
        answer = self.api.get(f"/api/v1/library/pictures/{A}/file/jpeg?v=1")
        image = Image.open(io.BytesIO(answer.content))
        self.assertEqual((image.format, max(image.size)), ("JPEG", photos.LARGE))

    def test_the_made_ones_do_not_pile_up(self):
        store = photos.Made(self.dir / "m", 25)
        for n in range(4):
            store.get(f"p{n}", photos.TILE, lambda to: to.write_bytes(b"x" * 10))
        store.trim()
        self.assertEqual(len(list((self.dir / "m").rglob("*.webp"))), 2)

    def test_what_is_not_there(self):
        self.assertEqual(self.api.get(f"/api/v1/library/pictures/{B}").status_code, 404)
        for path in ("pictures/..%2Fusers", f"pictures/{A}/other", "pictures?album=x"):
            self.assertEqual(self.api.get(f"/api/v1/library/{path}").status_code, 404)
        self.shelf.down = True
        self.assertEqual(self.api.get("/api/v1/library/albums").status_code, 503)


if __name__ == "__main__":
    unittest.main()
