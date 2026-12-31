"""Pictures for Harrbor's Photos, from an Immich that is made up here."""

import io
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import Image

import photos

A, B, C, ALBUM = (f"00000000-0000-4000-8000-00000000000{n}" for n in (1, 2, 3, 9))


def png(width, height):
    out = io.BytesIO()
    Image.new("RGB", (width, height), (200, 80, 40)).save(out, "PNG")
    return out.getvalue()


class PhotosTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = Path(folder.name)
        self.good, self.signed_in, self.asked, self.down, self.raw = "first", 0, [], False, False
        self.api = self.client()

    def sign_in(self):
        self.signed_in += 1
        return self.good

    def client(self, **more):
        app = FastAPI()
        app.include_router(photos.create_photos_router(photos.PhotosConfig(
            require_auth=lambda: None, cache_dir=self.dir / "made",
            library=photos.ImmichLibrary(url="http://immich", sign_in=self.sign_in, session_file=self.dir / "session",
                                         transport=httpx.MockTransport(self.immich)), **more)))
        return TestClient(app)

    def immich(self, request):
        if self.down:
            raise httpx.ConnectError("no")
        if request.headers["authorization"] != f"Bearer {self.good}":
            return httpx.Response(401)
        path, asked = request.url.path.removeprefix("/api"), dict(request.url.params)
        self.asked.append((path, asked))
        if path == "/timeline/buckets":
            return httpx.Response(200, json=[{"timeBucket": "2026-12-01", "count": 2}, {"timeBucket": "2026-01-01", "count": 1}])
        if path == "/timeline/bucket":
            ids = [A, B] if asked["timeBucket"] == "2026-12-01" else [C]
            n = len(ids)
            return httpx.Response(200, json={
                "id": ids, "ratio": [0.75] * n, "fileCreatedAt": ["2026-12-30T20:00:00.000Z"] * n, "localOffsetHours": [5] * n,
                "isImage": [i != C for i in ids], "isFavorite": [False] * n, "thumbhash": ["x"] * n, "duration": [4200 if i == C else None for i in ids],
                "stack": [[ALBUM, "2"] if i == A else None for i in ids]})
        if path == "/albums":
            return httpx.Response(200, json=[{"id": ALBUM, "albumName": "Scenes", "assetCount": 2, "albumThumbnailAssetId": A}])
        if path.startswith("/stacks/"):
            return httpx.Response(200, json={"primaryAssetId": A, "assets": [self.asset(B), self.asset(A)]})
        if path.endswith("/thumbnail"):
            return httpx.Response(200, content=png(960, 1440), headers={"content-type": "image/png"})
        if path.endswith("/original"):
            if self.raw:
                return httpx.Response(200, content=b"not a picture")
            return httpx.Response(200, content=png(4500, 6000), headers={"content-type": "image/png"})
        if path == f"/assets/{A}":
            return httpx.Response(200, json=self.asset(A) | {"stack": {"id": ALBUM}})
        return httpx.Response(400)

    @staticmethod
    def asset(i):
        return {"id": i, "type": "IMAGE", "originalFileName": f"{i[-1]}.png", "width": 4500, "height": 6000, "thumbhash": "x",
                "localDateTime": "2026-12-31T01:00:00.000Z", "exifInfo": {"fileSizeInByte": 5, "make": "Sony"}}

    def test_the_whole_list_newest_first_and_only_when_it_changed(self):
        answer = self.api.get("/api/v1/library/pictures")
        rows = answer.json()["pictures"]
        self.assertEqual([r[0] for r in rows], [A, B, C])
        self.assertEqual(rows[0][1:6], [0.75, 1798678800, 0, 2, False])  # 31 December, 01:00 there
        self.assertEqual((rows[2][3], rows[2][7], rows[0][7]), (1, 4, 0))
        for tag in (answer.headers["etag"], "W/" + answer.headers["etag"]):
            self.assertEqual(self.api.get("/api/v1/library/pictures", headers={"if-none-match": tag}).status_code, 304)
        self.api.get("/api/v1/library/pictures", params={"album": ALBUM})
        self.assertEqual(self.asked[-1][1]["albumId"], ALBUM)

    def test_signs_in_once_and_again_when_the_session_ended(self):
        self.api.get("/api/v1/library/albums")
        self.assertEqual((self.dir / "session").stat().st_mode & 0o777, 0o600)
        self.client().get("/api/v1/library/albums")
        self.assertEqual(self.signed_in, 1, "kept over a restart")
        self.good = "second"
        self.assertEqual(self.client().get("/api/v1/library/albums").json()["albums"][0]["name"], "Scenes")
        self.assertEqual(self.signed_in, 2)

    def test_a_picture_with_its_stack(self):
        told = self.api.get(f"/api/v1/library/pictures/{A}").json()
        self.assertEqual([p["id"] for p in told["stack"]], [A, B])
        self.assertEqual((told["albums"], told["camera"], told["width"]), (["Scenes"], "Sony", 4500))

    def test_sizes_are_made_once(self):
        for size, edge in (("tile", photos.TILE), ("large", photos.LARGE)):
            for _ in range(2):
                answer = self.api.get(f"/api/v1/library/pictures/{A}/{size}?v=1")
                self.assertEqual(max(Image.open(io.BytesIO(answer.content)).size), edge)
                self.assertIn("immutable", answer.headers["cache-control"])
        self.assertEqual(len([p for p, _ in self.asked if p.startswith("/assets")]), 2)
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
        self.raw = True
        self.assertEqual(Image.open(io.BytesIO(self.api.get(f"/api/v1/library/pictures/{A}/large").content)).size, (960, 1440))

    def test_every_pixel_in_parts(self):
        sizes = []
        for column, row in ((0, 0), (4, 5)):
            answer = self.api.get(f"/api/v1/library/pictures/{A}/part/{column}/{row}?v=1")
            sizes.append(Image.open(io.BytesIO(answer.content)).size)
        self.assertEqual(sizes, [(1024, 1024), (4500 - 4096, 6000 - 5120)])
        self.assertEqual(self.api.get(f"/api/v1/library/pictures/{A}/part/9/9?v=1").status_code, 404)
        self.assertEqual(len([p for p, _ in self.asked if p.endswith("/original")]), 1, "cut once")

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
        self.down = True
        self.assertEqual(self.api.get("/api/v1/library/albums").status_code, 503)


if __name__ == "__main__":
    unittest.main()
