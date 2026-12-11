#!/usr/bin/env python3
"""Regression tests for lib/harrbor.py built-in bundle logic (pure temp dirs, no docker)."""
import hashlib
import json
import os
import shutil
import sys
import tempfile
import unittest

TMP = tempfile.mkdtemp(prefix="test-harrbor-bundle-")
os.environ["HARRBOR_STATE"] = TMP

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(KIT, "lib"))

import harrbor  # noqa: E402


class TestHarrborBundle(unittest.TestCase):
    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(TMP, ignore_errors=True)

    def test_classify_and_mime(self):
        self.assertTrue(harrbor.classify("dash/assets/dashboard-DQCDrE8z.js"))
        self.assertTrue(harrbor.classify("dash/studio/media/d7359271a941f52a6ddf.jpg"))
        self.assertTrue(harrbor.classify("immich/_app/immutable/entry/start.CARQQY7C.js"))
        self.assertFalse(harrbor.classify("dash/"))
        self.assertFalse(harrbor.classify("dash/studio/studio.js"))
        self.assertFalse(harrbor.classify("immich/manifest.json"))
        self.assertFalse(harrbor.classify("howlesh-foto-scale/static/app.js"))

        self.assertEqual(harrbor.mime_of("app.mjs"), "text/javascript")
        self.assertEqual(harrbor.mime_of("icon.svg"), "image/svg+xml")
        self.assertEqual(harrbor.mime_of("inter.woff2"), "font/woff2")
        self.assertEqual(harrbor.mime_of("favicon.ico"), "image/x-icon")
        self.assertEqual(harrbor.mime_of("unknown.xyz"), "application/octet-stream")

    def test_entries_for_exclusions_and_roots(self):
        umbrel_hashes = {
            "index.html": ("aaaa1111aaaa1111", 100),
            "index.html.studio-orig": ("bbbb2222bbbb2222", 100),
            "assets/onboarding/intro.mp4": ("cccc3333cccc3333", 500),
            "assets/whats-new/v2.js": ("dddd4444dddd4444", 500),
            "assets/dashboard-DQCDrE8z.js": ("eeee5555eeee5555", 1200),
            "assets/app.js.gz": ("ffff6666ffff6666", 400),
            "assets/.DS_Store": ("1111000011110000", 10),
        }
        ents = harrbor.entries_for("dash", umbrel_hashes, "", harrbor.exclude_umbrel, "index.html")
        self.assertEqual(set(ents.keys()), {"dash/", "dash/assets/dashboard-DQCDrE8z.js"})
        self.assertEqual(ents["dash/"]["fb"], 1)
        self.assertEqual(ents["dash/assets/dashboard-DQCDrE8z.js"]["i"], 1)

        immich_hashes = {
            "index.html": ("1111222233334444", 200),
            "index.html.br": ("2222333344445555", 90),
            "service-worker.js": ("3333444455556666", 80),
            "_app/immutable/app.RaxbzedJ.js": ("4444555566667777", 900),
            "manifest.json": ("5555666677778888", 50),
        }
        ients = harrbor.entries_for("immich", immich_hashes, "", harrbor.exclude_app, "index.html")
        self.assertEqual(set(ients.keys()), {"immich/", "immich/_app/immutable/app.RaxbzedJ.js", "immich/manifest.json"})
        self.assertEqual(ients["immich/"]["fb"], 1)
        self.assertEqual(ients["immich/_app/immutable/app.RaxbzedJ.js"]["i"], 1)
        self.assertNotIn("i", ients["immich/manifest.json"])

        sv_ents = harrbor.entries_for("dash", {"studio.js": ("9999aaaabbbbcccc", 500)}, "studio/", sv=True)
        self.assertEqual(sv_ents["dash/studio/studio.js"]["sv"], 1)

    def test_collect_from_dedup_and_live_manifest(self):
        src_dash = os.path.join(TMP, "src_dash")
        src_imm = os.path.join(TMP, "src_imm")
        src_foto = os.path.join(TMP, "src_foto")
        dest = os.path.join(TMP, "out_bundle")
        os.makedirs(os.path.join(src_dash, "assets"), exist_ok=True)
        os.makedirs(os.path.join(src_imm, "_app", "immutable"), exist_ok=True)
        os.makedirs(src_foto, exist_ok=True)

        same_bytes = b"console.log('shared');"
        same_h = hashlib.sha256(same_bytes).hexdigest()[:16]
        with open(os.path.join(src_dash, "index.html"), "wb") as f:
            f.write(b"<html>dash</html>")
        with open(os.path.join(src_dash, "assets", "dash-AbCd1234.js"), "wb") as f:
            f.write(same_bytes)
        with open(os.path.join(src_imm, "index.html"), "wb") as f:
            f.write(b"<html>imm</html>")
        with open(os.path.join(src_imm, "_app", "immutable", "app.js"), "wb") as f:
            f.write(same_bytes)
        with open(os.path.join(src_imm, "manifest.json"), "wb") as f:
            f.write(b'{"name":"Immich"}')
        with open(os.path.join(src_foto, "index.html"), "wb") as f:
            f.write(b"<html>foto</html>")
        with open(os.path.join(src_foto, "app.js"), "wb") as f:
            f.write(b"console.log('foto');")

        info = harrbor.collect_from(
            [
                ("dash", src_dash, "", harrbor.exclude_umbrel, "index.html", False, None),
                ("immich", src_imm, "", harrbor.exclude_app, "index.html", False, None),
                ("howlesh-foto-scale", src_foto, "static/", harrbor.exclude_app, "index.html", False, None),
            ],
            dest,
            {"dash": "harrbor.com", "studio_v": "f32bce4e77", "key": "k1", "hosts": {"immich": "immich"}},
        )
        self.assertEqual(info["files"], 7)
        # two files share same_bytes, so blobs == files - 1
        self.assertEqual(info["blobs"], 6)
        self.assertTrue(os.path.isfile(os.path.join(dest, "f", same_h)))
        with open(os.path.join(dest, "bundle.json"), encoding="utf-8") as f:
            bj = json.load(f)
        self.assertEqual(bj["v"], 1)
        self.assertEqual(bj["studio_v"], "f32bce4e77")
        self.assertEqual(bj["files"]["dash/"]["fb"], 1)
        self.assertEqual(bj["files"]["howlesh-foto-scale/static/app.js"]["h"],
                         hashlib.sha256(b"console.log('foto');").hexdigest()[:16])
        self.assertNotIn("howlesh-foto-scale/static/index.html", bj["files"])

        live = harrbor.live_manifest_from(bj["files"], bj["hosts"], "k1", "f32bce4e77", "harrbor.com")
        self.assertEqual(set(live["files"].keys()), {"immich/manifest.json", "howlesh-foto-scale/static/app.js"})

    def test_stale_ok_and_bundle_key(self):
        live = {"files": {"immich/manifest.json": {"h": "1111222233334444"}}}
        self.assertTrue(harrbor.stale_ok({"h": "aaaa", "i": 1}, "immich/_app/immutable/x.js", live, "", "v1"))
        self.assertTrue(harrbor.stale_ok({"h": "bbbb", "sv": 1}, "dash/studio/studio.js", live, "v1", "v1"))
        self.assertFalse(harrbor.stale_ok({"h": "bbbb", "sv": 1}, "dash/studio/studio.js", live, "v2", "v1"))
        self.assertFalse(harrbor.stale_ok({"h": "bbbb", "sv": 1}, "dash/studio/studio.js", live, "", "v1"))
        self.assertTrue(harrbor.stale_ok({"h": "1111222233334444"}, "immich/manifest.json", live, "", "v1"))
        self.assertFalse(harrbor.stale_ok({"h": "0000"}, "immich/manifest.json", live, "", "v1"))
        self.assertTrue(harrbor.stale_ok({"h": "0000"}, "immich/manifest.json", None, "", "v1"))
        self.assertFalse(harrbor.stale_ok({"h": "cccc", "fb": 1}, "dash/", live, "", "v1", offline=False, navigation=True))
        self.assertFalse(harrbor.stale_ok({"h": "cccc", "fb": 1}, "dash/", live, "", "v1", offline=True, navigation=False))
        self.assertTrue(harrbor.stale_ok({"h": "cccc", "fb": 1}, "dash/", live, "", "v1", offline=True, navigation=True))

        k1 = harrbor.bundle_key("u1", "i1", {"app.js": ("aaaa", 10)})
        k2 = harrbor.bundle_key("u2", "i1", {"app.js": ("aaaa", 10)})
        k3 = harrbor.bundle_key("u1", "i2", {"app.js": ("aaaa", 10)})
        k4 = harrbor.bundle_key("u1", "i1", {"app.js": ("bbbb", 10)})
        self.assertNotEqual(k1, k2)
        self.assertNotEqual(k1, k3)
        self.assertNotEqual(k1, k4)


    def test_build_records_src_hash_and_check_skips_rebuild(self):
        # Static check that cmd_build persists src_hash and kit so cmd_check stays idempotent
        with open(os.path.join(KIT, "lib", "harrbor.py"), encoding="utf-8") as fp:
            harrbor_py = fp.read()
        self.assertIn('st["src_hash"] = src_hash()', harrbor_py)
        self.assertIn('st["kit"] = kit_version()', harrbor_py)

        with tempfile.TemporaryDirectory() as td:
            orig_attrs = {k: getattr(harrbor, k) for k in ("STATE_DIR", "STATE", "SETTINGS", "LOCK", "LOG", "OUT", "WORK", "KEYS", "FEED", "BUNDLE_LIVE", "SRC")}
            src_dir = os.path.join(td, "src")
            os.makedirs(src_dir)
            with open(os.path.join(src_dir, "main.js"), "w", encoding="utf-8") as fp:
                fp.write("console.log(1);")
            harrbor.STATE_DIR = td
            harrbor.STATE = os.path.join(td, "state.json")
            harrbor.SETTINGS = os.path.join(td, "settings.json")
            harrbor.BUNDLE_LIVE = os.path.join(td, "bundle-live.json")
            harrbor.SRC = src_dir
            cur_hash = harrbor.src_hash()
            harrbor.save(harrbor.SETTINGS, {"auto": True, "engine": "chromium"})
            harrbor.save(harrbor.STATE, {
                "build": 38,
                "engine_key": "chromium",
                "engine_version": "45.7.0",
                "src_hash": cur_hash,
                "kit": harrbor.kit_version(),
                "bundle": {"key": "k-same"},
                "windows": {"build": 38},
                "android": {"build": 38},
            })
            orig_latest = harrbor.ENGINES["chromium"].latest
            orig_manifest = harrbor.write_live_manifest
            orig_cron = harrbor.ensure_cron
            orig_build = harrbor.cmd_build
            built = []
            try:
                harrbor.ENGINES["chromium"].latest = staticmethod(lambda: {"engine": "45.7.0", "android": "system"})
                harrbor.write_live_manifest = lambda: {"key": "k-same"}
                harrbor.ensure_cron = lambda: None
                harrbor.cmd_build = lambda *a, **k: (built.append(a), 0)[1]
                rc = harrbor.cmd_check([])
                self.assertEqual(rc, 0)
                self.assertEqual(built, [], "cmd_check must not rebuild when src_hash, engine, and bundle key match")
            finally:
                harrbor.ENGINES["chromium"].latest = orig_latest
                harrbor.write_live_manifest = orig_manifest
                harrbor.ensure_cron = orig_cron
                harrbor.cmd_build = orig_build
                for k, v in orig_attrs.items():
                    setattr(harrbor, k, v)

if __name__ == "__main__":
    unittest.main(verbosity=2)
