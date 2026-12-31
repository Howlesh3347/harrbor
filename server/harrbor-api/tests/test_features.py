"""The switches of what Harrbor adds to Wealthfolio."""

import json
import unittest

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

import features


class FeaturesTests(unittest.TestCase):
    def setUp(self):
        self.wealthfolio, self.down = {"live_prices": True, "psx_prices": True}, False

        def answer(request):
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
            require_auth=lambda: None, log_event=lambda *a: None,
            wealthfolio_url="http://wealthfolio", transport=httpx.MockTransport(answer))))
        self.api = TestClient(app)

    def apps(self):
        return {a["app"]: a for a in self.api.get("/api/v1/app-features").json()["apps"]}

    def test_wealthfolio_keeps_its_own_and_says_what_it_relies_on(self):
        self.api.put("/api/v1/app-features/wealthfolio/live_prices", json={"on": False})
        self.assertFalse(self.wealthfolio["live_prices"])
        about = {f["id"]: f["about"] for f in self.apps()["wealthfolio"]["features"]}
        self.assertEqual(about["psx_prices"], "Works better with Frequent price updates.")
        self.down = True
        self.assertNotIn("wealthfolio", self.apps())
        self.assertEqual(self.api.put("/api/v1/app-features/wealthfolio/live_prices", json={"on": True}).status_code, 503)

    def test_nothing_else_can_be_written(self):
        for path in ("notes/other", "other/compare", "wealthfolio/compare"):
            self.assertEqual(self.api.put(f"/api/v1/app-features/{path}", json={"on": True}).status_code, 404)
        self.assertEqual(self.wealthfolio, {"live_prices": True, "psx_prices": True})


if __name__ == "__main__":
    unittest.main()
