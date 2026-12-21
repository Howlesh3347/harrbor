"""Regression tests for the Files API (files_api.py)."""

import importlib.util
import io
import os
import shutil
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

from fastapi.testclient import TestClient

API_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(API_DIR))


def _load_app(tmp: Path):
    root = tmp / "gdrive"
    (root / "Personal-Harrbor" / "Documents" / "Deep" / "Deeper").mkdir(parents=True)
    (root / "Work-Nextcloud" / "Projects").mkdir(parents=True)
    os.environ.update(
        {
            "HARRBOR_DB_FILE": str(tmp / "data" / "harrbor.db"),
            "HARRBOR_GDRIVE_ROOT": str(root),
            "HARRBOR_GDRIVE_PERSONAL": str(root / "Personal-Harrbor"),
            "HARRBOR_GDRIVE_WORK": str(root / "Work-Nextcloud"),
            "HARRBOR_API_TOKEN": "",
            "HARRBOR_ENABLE_LEGACY_MEDIA": "0",
            "HARRBOR_INDEX_DISABLED": "1",
        }
    )
    (tmp / "data").mkdir(exist_ok=True)
    spec = importlib.util.spec_from_file_location(f"harrbor_app_{id(tmp)}", API_DIR / "app.py")
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module, root


class FilesApiTests(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)
        self.api, self.root = _load_app(self.tmp)
        self.client = TestClient(self.api.app)
        self.personal = self.root / "Personal-Harrbor"
        self.work = self.root / "Work-Nextcloud"
        (self.personal / "Documents" / "notes.md").write_text("# Notes\nhello\n")
        (self.personal / "Documents" / "Deep" / "Deeper" / "needle-report.pdf").write_bytes(b"%PDF-1.4 fake")
        (self.work / "Projects" / "plan.txt").write_text("work only")
        self.big = self.personal / "video.mp4"
        self.big.write_bytes(bytes(range(256)) * 4096)  # 1 MiB

    def tearDown(self) -> None:
        self.client.close()
        self._tmp.cleanup()

    # --- streaming -------------------------------------------------------

    def test_download_supports_range_requests(self) -> None:
        r = self.client.get(
            "/api/v1/files/download",
            params={"path": "/Personal-Harrbor/video.mp4"},
            headers={"Range": "bytes=1000-1999"},
        )
        self.assertEqual(r.status_code, 206)
        self.assertEqual(len(r.content), 1000)
        self.assertEqual(r.content, self.big.read_bytes()[1000:2000])
        self.assertTrue(r.headers["content-range"].startswith("bytes 1000-1999/"))

    def test_download_whole_file_and_work_is_readable(self) -> None:
        r = self.client.get("/api/v1/files/download", params={"path": "/Work-Nextcloud/Projects/plan.txt"})
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.text, "work only")

    # --- safety ----------------------------------------------------------

    def test_path_traversal_and_unknown_roots_are_refused(self) -> None:
        for bad in ["/Personal-Harrbor/../Work-Nextcloud/Projects/plan.txt", "/etc/passwd", "/../../etc/passwd"]:
            r = self.client.get("/api/v1/files/download", params={"path": bad})
            self.assertIn(r.status_code, (400, 403), bad)

    def test_every_write_to_work_is_refused(self) -> None:
        work_file = "/Work-Nextcloud/Projects/plan.txt"
        calls = [
            ("post", "/api/v1/files/rename", {"path": work_file, "new_name": "x.txt"}),
            ("post", "/api/v1/files/delete", {"paths": [work_file]}),
            ("post", "/api/v1/files/move", {"paths": [work_file], "destination": "/Personal-Harrbor"}),
            ("post", "/api/v1/files/copy", {"paths": ["/Personal-Harrbor/video.mp4"], "destination": "/Work-Nextcloud/Projects"}),
            ("put", "/api/v1/files/text", {"path": work_file, "text": "changed"}),
            ("post", "/api/v1/files/uploads", {"folder": "/Work-Nextcloud/Projects", "name": "a.txt", "size": 1}),
            ("post", "/api/v1/files/archive/extract", {"path": "/Personal-Harrbor/video.mp4", "destination": "/Work-Nextcloud"}),
        ]
        for method, url, body in calls:
            r = getattr(self.client, method)(url, json=body)
            self.assertEqual(r.status_code, 403, url)
        self.assertEqual((self.work / "Projects" / "plan.txt").read_text(), "work only")

    def test_copy_from_work_into_personal_is_allowed(self) -> None:
        r = self.client.post(
            "/api/v1/files/copy",
            json={"paths": ["/Work-Nextcloud/Projects/plan.txt"], "destination": "/Personal-Harrbor/Documents"},
        )
        self.assertEqual(r.status_code, 200, r.text)
        self.assertTrue((self.personal / "Documents" / "plan.txt").exists())
        self.assertTrue((self.work / "Projects" / "plan.txt").exists())

    def test_invalid_names_are_refused(self) -> None:
        for name in ["", "..", "a/b", ".harrbor-trash", "a\\b"]:
            r = self.client.post(
                "/api/v1/files/rename",
                json={"path": "/Personal-Harrbor/Documents/notes.md", "new_name": name},
            )
            self.assertEqual(r.status_code, 400, name)

    # --- operations ------------------------------------------------------

    def test_rename_move_copy(self) -> None:
        r = self.client.post(
            "/api/v1/files/rename",
            json={"path": "/Personal-Harrbor/Documents/notes.md", "new_name": "ideas.md"},
        )
        self.assertEqual(r.json()["path"], "/Personal-Harrbor/Documents/ideas.md")
        r = self.client.post(
            "/api/v1/files/move",
            json={"paths": ["/Personal-Harrbor/Documents/ideas.md"], "destination": "/Personal-Harrbor"},
        )
        self.assertEqual(r.status_code, 200)
        self.assertTrue((self.personal / "ideas.md").exists())
        r = self.client.post(
            "/api/v1/files/copy",
            json={"paths": ["/Personal-Harrbor/ideas.md"], "destination": "/Personal-Harrbor"},
        )
        self.assertEqual(r.json()["items"][0]["to"], "/Personal-Harrbor/ideas (2).md")

    def test_folder_cannot_move_into_itself(self) -> None:
        r = self.client.post(
            "/api/v1/files/move",
            json={"paths": ["/Personal-Harrbor/Documents"], "destination": "/Personal-Harrbor/Documents/Deep"},
        )
        self.assertEqual(r.status_code, 400)

    def test_delete_goes_to_trash_and_restores(self) -> None:
        r = self.client.post("/api/v1/files/delete", json={"paths": ["/Personal-Harrbor/Documents/notes.md"]})
        self.assertEqual(r.status_code, 200)
        self.assertFalse((self.personal / "Documents" / "notes.md").exists())

        listing = self.client.get("/api/v1/files/list", params={"path": "/Personal-Harrbor"}).json()
        self.assertNotIn(".harrbor-trash", [e["name"] for e in listing["entries"]])

        trash = self.client.get("/api/v1/files/trash").json()["items"]
        self.assertEqual(trash[0]["original_path"], "/Personal-Harrbor/Documents/notes.md")

        r = self.client.post("/api/v1/files/trash/restore", json={"ids": [trash[0]["id"]]})
        self.assertEqual(r.json()["restored"], ["/Personal-Harrbor/Documents/notes.md"])
        self.assertEqual((self.personal / "Documents" / "notes.md").read_text(), "# Notes\nhello\n")
        self.assertEqual(self.client.get("/api/v1/files/trash").json()["items"], [])

    def test_restore_recreates_missing_parent_and_avoids_overwrite(self) -> None:
        trashed = self.client.post(
            "/api/v1/files/delete", json={"paths": ["/Personal-Harrbor/Documents/notes.md"]}
        ).json()["trashed"][0]
        (self.personal / "Documents" / "notes.md").write_text("newer")
        r = self.client.post("/api/v1/files/trash/restore", json={"ids": [trashed["id"]]})
        self.assertEqual(r.json()["restored"], ["/Personal-Harrbor/Documents/notes (2).md"])
        self.assertEqual((self.personal / "Documents" / "notes.md").read_text(), "newer")

    def test_trash_purges_after_retention(self) -> None:
        self.client.post("/api/v1/files/delete", json={"paths": ["/Personal-Harrbor/video.mp4"]})
        removed = self.api.files_router.purge_trash(max_age_days=-1)
        self.assertEqual(removed, 1)

    def test_empty_trash(self) -> None:
        self.client.post("/api/v1/files/delete", json={"paths": ["/Personal-Harrbor/video.mp4"]})
        r = self.client.post("/api/v1/files/trash/empty", json={})
        self.assertEqual(r.json()["removed"], 1)

    # --- text ------------------------------------------------------------

    def test_text_read_write_with_conflict_check(self) -> None:
        r = self.client.get("/api/v1/files/text", params={"path": "/Personal-Harrbor/Documents/notes.md"})
        doc = r.json()
        self.assertIn("hello", doc["text"])
        ok = self.client.put(
            "/api/v1/files/text",
            json={"path": doc["path"], "text": "updated", "expected_modified": doc["modified"]},
        )
        self.assertEqual(ok.status_code, 200)
        stale = self.client.put(
            "/api/v1/files/text",
            json={"path": doc["path"], "text": "lost", "expected_modified": doc["modified"] - 100},
        )
        self.assertEqual(stale.status_code, 409)
        self.assertEqual((self.personal / "Documents" / "notes.md").read_text(), "updated")

    # --- uploads ---------------------------------------------------------

    def test_resumable_upload_survives_interruption(self) -> None:
        payload = os.urandom(300_000)
        start = self.client.post(
            "/api/v1/files/uploads",
            json={"folder": "/Personal-Harrbor/Documents", "name": "clip.bin", "size": len(payload)},
        ).json()
        uid = start["id"]
        r = self.client.put(f"/api/v1/files/uploads/{uid}", params={"offset": 0}, content=payload[:100_000])
        self.assertEqual(r.json()["offset"], 100_000)

        # A retried chunk with the wrong offset is rejected and reports where to resume.
        r = self.client.put(f"/api/v1/files/uploads/{uid}", params={"offset": 0}, content=payload[:100_000])
        self.assertEqual(r.status_code, 409)
        self.assertEqual(r.json()["offset"], 100_000)

        resume_at = self.client.get(f"/api/v1/files/uploads/{uid}").json()["offset"]
        self.client.put(f"/api/v1/files/uploads/{uid}", params={"offset": resume_at}, content=payload[resume_at:])

        done = self.client.post(f"/api/v1/files/uploads/{uid}/complete").json()
        self.assertEqual(done["path"], "/Personal-Harrbor/Documents/clip.bin")
        self.assertEqual((self.personal / "Documents" / "clip.bin").read_bytes(), payload)

    def test_upload_cannot_complete_early_or_overflow(self) -> None:
        uid = self.client.post(
            "/api/v1/files/uploads",
            json={"folder": "/Personal-Harrbor", "name": "a.bin", "size": 10},
        ).json()["id"]
        self.assertEqual(self.client.post(f"/api/v1/files/uploads/{uid}/complete").status_code, 409)
        r = self.client.put(f"/api/v1/files/uploads/{uid}", params={"offset": 0}, content=b"x" * 11)
        self.assertEqual(r.status_code, 400)

    def test_upload_never_overwrites(self) -> None:
        uid = self.client.post(
            "/api/v1/files/uploads",
            json={"folder": "/Personal-Harrbor/Documents", "name": "notes.md", "size": 3},
        ).json()["id"]
        self.client.put(f"/api/v1/files/uploads/{uid}", params={"offset": 0}, content=b"new")
        done = self.client.post(f"/api/v1/files/uploads/{uid}/complete").json()
        self.assertEqual(done["path"], "/Personal-Harrbor/Documents/notes (2).md")

    # --- search ----------------------------------------------------------

    def test_search_finds_deep_files_and_updates_after_operations(self) -> None:
        self.client.post("/api/v1/files/search/reindex")
        res = self.client.get("/api/v1/files/search", params={"q": "needle"}).json()["results"]
        self.assertEqual(res[0]["path"], "/Personal-Harrbor/Documents/Deep/Deeper/needle-report.pdf")
        self.assertEqual(res[0]["kind"], "pdf")

        self.client.post(
            "/api/v1/files/rename",
            json={"path": res[0]["path"], "new_name": "haystack.pdf"},
        )
        self.assertEqual(self.client.get("/api/v1/files/search", params={"q": "needle"}).json()["results"], [])
        self.assertEqual(len(self.client.get("/api/v1/files/search", params={"q": "hay"}).json()["results"]), 1)

        work = self.client.get("/api/v1/files/search", params={"q": "plan", "root": "Work-Nextcloud"}).json()
        self.assertTrue(work["results"][0]["read_only"])

    def test_search_skips_trash(self) -> None:
        self.client.post("/api/v1/files/delete", json={"paths": ["/Personal-Harrbor/Documents/notes.md"]})
        self.client.post("/api/v1/files/search/reindex")
        self.assertEqual(self.client.get("/api/v1/files/search", params={"q": "notes"}).json()["results"], [])

    # --- thumbnails ------------------------------------------------------

    def test_image_thumbnail_is_cached_webp(self) -> None:
        from PIL import Image

        buf = io.BytesIO()
        Image.new("RGB", (1200, 800), (200, 30, 30)).save(buf, "JPEG")
        (self.personal / "photo.jpg").write_bytes(buf.getvalue())
        r = self.client.get("/api/v1/files/thumb", params={"path": "/Personal-Harrbor/photo.jpg", "size": 256})
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.headers["content-type"], "image/webp")
        with Image.open(io.BytesIO(r.content)) as im:
            self.assertEqual(max(im.size), 256)
        self.assertEqual(
            self.client.get("/api/v1/files/thumb", params={"path": "/Personal-Harrbor/photo.jpg", "size": 999}).status_code,
            400,
        )

    @unittest.skipUnless(shutil.which("ffmpeg"), "ffmpeg not installed")
    def test_video_thumbnail(self) -> None:
        import subprocess

        video = self.personal / "real.mp4"
        subprocess.run(
            ["ffmpeg", "-y", "-f", "lavfi", "-i", "testsrc=duration=3:size=320x240:rate=10", str(video)],
            check=True,
            capture_output=True,
        )
        r = self.client.get("/api/v1/files/thumb", params={"path": "/Personal-Harrbor/real.mp4", "size": 128})
        self.assertEqual(r.status_code, 200, r.text)

    # --- archives --------------------------------------------------------

    def test_zip_list_and_safe_extract(self) -> None:
        archive = self.personal / "bundle.zip"
        with zipfile.ZipFile(archive, "w") as zf:
            zf.writestr("a.txt", "A")
            zf.writestr("sub/b.txt", "B")
        listing = self.client.get("/api/v1/files/archive", params={"path": "/Personal-Harrbor/bundle.zip"}).json()
        self.assertEqual({e["name"] for e in listing["entries"]}, {"a.txt", "sub/b.txt"})
        r = self.client.post(
            "/api/v1/files/archive/extract",
            json={"path": "/Personal-Harrbor/bundle.zip", "destination": "/Personal-Harrbor"},
        )
        self.assertEqual(r.json()["path"], "/Personal-Harrbor/bundle")
        self.assertEqual((self.personal / "bundle" / "sub" / "b.txt").read_text(), "B")

    def test_zip_slip_is_blocked(self) -> None:
        archive = self.personal / "evil.zip"
        with zipfile.ZipFile(archive, "w") as zf:
            zf.writestr("../../escaped.txt", "x")
        r = self.client.post(
            "/api/v1/files/archive/extract",
            json={"path": "/Personal-Harrbor/evil.zip", "destination": "/Personal-Harrbor"},
        )
        self.assertEqual(r.status_code, 400)
        self.assertFalse((self.root / "escaped.txt").exists())

    # --- office preview --------------------------------------------------

    def test_office_preview_reports_when_not_configured(self) -> None:
        (self.personal / "report.docx").write_bytes(b"PK fake docx")
        r = self.client.get("/api/v1/files/preview", params={"path": "/Personal-Harrbor/report.docx"})
        self.assertEqual(r.status_code, 501)

    def test_office_preview_converts_once_and_caches(self) -> None:
        import httpx
        from unittest import mock

        os.environ["HARRBOR_GOTENBERG_URL"] = "http://gotenberg.test:3000"
        try:
            api, root = _load_app(self.tmp / "with-gotenberg")
        finally:
            os.environ.pop("HARRBOR_GOTENBERG_URL", None)
        (root / "Personal-Harrbor" / "report.docx").write_bytes(b"PK fake docx")
        calls = []

        def fake_post(url, files=None, timeout=None):
            calls.append(url)
            return httpx.Response(200, content=b"%PDF-1.7 converted", request=httpx.Request("POST", url))

        with TestClient(api.app) as client, mock.patch.object(httpx, "post", fake_post):
            for _ in range(2):
                r = client.get("/api/v1/files/preview", params={"path": "/Personal-Harrbor/report.docx"})
                self.assertEqual(r.status_code, 200)
                self.assertEqual(r.headers["content-type"], "application/pdf")
                self.assertEqual(r.content, b"%PDF-1.7 converted")
        self.assertEqual(calls, ["http://gotenberg.test:3000/forms/libreoffice/convert"])

    # --- stat ------------------------------------------------------------

    def test_stat_reports_viewer_kind(self) -> None:
        r = self.client.get("/api/v1/files/stat", params={"path": "/Personal-Harrbor/Documents/notes.md"}).json()
        self.assertEqual(r["kind"], "text")
        self.assertFalse(r["read_only"])


if __name__ == "__main__":
    unittest.main()
