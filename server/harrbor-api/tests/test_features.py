"""The switches of what Harrbor adds to Immich and Wealthfolio."""

import json
import tempfile
import unittest
from pathlib import Path

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

import features


class FeaturesTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = Path(folder.name)
        self.wealthfolio, self.down = {"live_prices": True, "psx_prices": True}, False

        def answer(request):
            if request.url.host == "immich":
                return httpx.Response(200, json={"major": 3, "minor": 4, "patch": 3})
            if self.down:
                raise httpx.ConnectError("no")
            if request.method == "PUT":
                self.wealthfolio[request.url.path.rsplit("/", 1)[1]] = json.loads(request.read())["on"]
            without = [] if self.wealthfolio["live_prices"] else ["live_prices"]
            return httpx.Response(200, json=[
                {"id": i, "on": on, "pausedBy": [], "without": without if i == "psx_prices" else []}
                for i, on in self.wealthfolio.items()])

        app = FastAPI()
        app.include_router(features.create_features_router(features.FeaturesConfig(
            require_auth=lambda: None, log_event=lambda *a: None, immich_dir=self.dir,
            immich_url="http://immich", wealthfolio_url="http://wealthfolio", transport=httpx.MockTransport(answer))))
        self.api = TestClient(app)

    def apps(self):
        return {a["app"]: a for a in self.api.get("/api/v1/app-features").json()["apps"]}

    def test_a_switch_is_kept_in_a_file_of_one_length(self):
        file = self.dir / "features.json"
        lengths = set()
        for name in ("compare", "grid_zoom"):
            told = self.api.put(f"/api/v1/app-features/immich/{name}", json={"on": False}).json()["app"]
            self.assertFalse({f["id"]: f["on"] for f in told["features"]}[name])
            lengths.add(file.stat().st_size)
        self.assertEqual(json.loads(file.read_text())["off"], ["compare", "grid_zoom"])
        self.api.put("/api/v1/app-features/immich/compare", json={"on": True})
        self.assertEqual(json.loads(file.read_text())["off"], ["grid_zoom"])
        lengths.add(file.stat().st_size)
        self.assertEqual(lengths, {1024})
        self.assertLess(len(json.dumps({"off": [i for i, _, _ in features.IMMICH]})), 1024)

    def test_the_arrows_stay_without_swiping(self):
        self.api.put("/api/v1/app-features/immich/smooth_swipe", json={"on": False})
        about = {f["id"]: f["about"] for f in self.apps()["immich"]["features"]}
        self.assertIn("Waits for", about["no_arrows"])

    def test_says_when_a_new_immich_is_still_being_made(self):
        told = self.apps()["immich"]
        self.assertIn("3.4.3", told["note"])
        ready = {f["id"]: f["ready"] for f in told["features"]}
        self.assertTrue(ready["compare"])
        self.assertFalse(ready["grid_zoom"])
        (self.dir / "www-v3.4.3").mkdir()
        told = self.apps()["immich"]
        self.assertEqual(told["note"], "")
        self.assertTrue(all(f["ready"] for f in told["features"]))

    def test_wealthfolio_keeps_its_own_and_says_what_it_relies_on(self):
        self.api.put("/api/v1/app-features/wealthfolio/live_prices", json={"on": False})
        self.assertFalse(self.wealthfolio["live_prices"])
        about = {f["id"]: f["about"] for f in self.apps()["wealthfolio"]["features"]}
        self.assertEqual(about["psx_prices"], "Works better with Frequent price updates.")
        self.down = True
        self.assertNotIn("wealthfolio", self.apps())
        self.assertEqual(self.api.put("/api/v1/app-features/wealthfolio/live_prices", json={"on": True}).status_code, 503)

    def test_nothing_else_can_be_written(self):
        for path in ("immich/other", "other/compare", "wealthfolio/compare"):
            self.assertEqual(self.api.put(f"/api/v1/app-features/{path}", json={"on": True}).status_code, 404)
        self.assertEqual(list(self.dir.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
