"""Unit tests for harrbor-api v0.2.0 SQLite persistence and endpoints."""

import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path

API_PATH = Path(__file__).resolve().parent.parent / "app.py"


def _load_api(db_path: str):
    os.environ["HARRBOR_DB_FILE"] = db_path
    os.environ["HARRBOR_API_TOKEN"] = ""
    spec = importlib.util.spec_from_file_location("harrbor_api_app_v2", API_PATH)
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module


class HarrborApiV2Tests(unittest.TestCase):
    def test_sqlite_settings_photos_jobs_and_portfolio(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            api = _load_api(str(Path(tmp) / "harrbor.db"))

            health = api.health()
            self.assertTrue(health["ok"])
            self.assertTrue(health["db_ok"])
            self.assertFalse(health["kvm_required"])
            self.assertFalse(health["immich_required"])

            # Settings round-trip
            payload = {
                "shared": {"hub.display_name": "Talha"},
                "overrides": {"desktop": {"hub.launcher_layout": "grid"}, "android": {}},
            }
            api.put_settings(payload)
            loaded = api.get_settings()
            self.assertEqual(
                json.dumps(loaded, sort_keys=True),
                json.dumps(payload, sort_keys=True),
            )

            # Photos registration, duplicate detection, and stacking
            first = api.register_photo(
                {
                    "title": "Harbor Dusk",
                    "drive_path": "/Personal-Harrbor/Photos/harbor.webp",
                    "thumb_path": "/Personal-Harrbor/Photos/_thumbs/harbor.webp",
                    "sha256": "abc123",
                    "width": 2000,
                    "height": 1333,
                    "size_bytes": 123456,
                }
            )
            self.assertTrue(first["ok"])
            self.assertFalse(first["duplicate"])

            dup = api.register_photo(
                {
                    "title": "Harbor Dusk Copy",
                    "drive_path": "/Personal-Harrbor/Photos/harbor2.webp",
                    "sha256": "abc123",
                }
            )
            self.assertTrue(dup["duplicate"])
            self.assertEqual(dup["id"], first["id"])

            stacked = api.register_photo(
                {
                    "title": "Harbor Dusk 6x",
                    "drive_path": "/Personal-Harrbor/Photos/harbor_6x.webp",
                    "stack_with_id": first["id"],
                    "upscaled_label": "Wonder 4 · 6x",
                }
            )
            self.assertTrue(stacked["stacked"])
            photos = api.list_photos()["photos"]
            self.assertEqual(len(photos), 1)
            self.assertTrue(photos[0]["is_stacked"])

            # Foto Scale queue lifecycle
            job = api.create_foto_job({"file_name": "ridge.png", "action": "cloudUpscale"})
            self.assertEqual(api.list_foto_jobs()["pending_count"], 1)
            api.update_foto_job(job["id"], {"status": "completed", "progress": 1.0})
            self.assertEqual(api.list_foto_jobs()["pending_count"], 0)
            cleared = api.clear_completed_foto_jobs()
            self.assertEqual(cleared["removed"], 1)

            # Portfolio zero-custody config & state
            api.put_portfolio_config({"dca_ratio": 0.8, "dip_reserve_ratio": 0.2})
            self.assertEqual(api.get_portfolio_config()["dca_ratio"], 0.8)
            api.put_portfolio_state({"dip_reserve_pkr": 50000})
            self.assertEqual(api.get_portfolio_state()["dip_reserve_pkr"], 50000)

            # Telemetry & logs
            telemetry = api.system_telemetry()
            self.assertFalse(telemetry["immich_required"])
            self.assertGreaterEqual(len(api.system_logs()["logs"]), 1)


if __name__ == "__main__":
    unittest.main()
