"""Unit tests for harrbor-api core helpers without requiring running uvicorn."""

import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path

API_PATH = Path(__file__).resolve().parent.parent / "app.py"


def _load_api():
    spec = importlib.util.spec_from_file_location("harrbor_api_app", API_PATH)
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module


class HarrborApiTests(unittest.TestCase):
    def test_health_and_settings_round_trip(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            os.environ["HARRBOR_SETTINGS_FILE"] = str(Path(tmp) / "settings.json")
            os.environ["HARRBOR_API_TOKEN"] = ""
            api = _load_api()

            health = api.health()
            self.assertTrue(health["ok"])
            self.assertFalse(health["kvm_required"])

            empty = api.get_settings()
            self.assertEqual(empty["shared"], {})

            payload = {
                "shared": {"hub.display_name": "Talha"},
                "overrides": {"desktop": {"hub.launcher_layout": "grid"}, "android": {}},
            }
            api.put_settings(payload)
            loaded = api.get_settings()
            self.assertEqual(json.dumps(loaded, sort_keys=True), json.dumps(payload, sort_keys=True))

            telemetry = api.system_telemetry()
            self.assertIn("disk_total_gb", telemetry)
            self.assertFalse(telemetry["kvm_required"])


if __name__ == "__main__":
    unittest.main()
