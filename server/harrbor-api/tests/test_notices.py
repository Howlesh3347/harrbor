import sys
import unittest
from pathlib import Path

import httpx
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from notices import NoticesConfig, create_notices_router  # noqa: E402


def alert(**part):
    return {
        "id": "1", "name": "Gold (1 tola)", "level": 10, "price": 390000.0, "high": 440000.0,
        "highDate": "2026-12-21", "currency": "PKR", "at": "2026-12-23T15:09:42.529901715Z",
        **part,
    }


class NoticesTests(unittest.TestCase):
    def setUp(self):
        self.reply = httpx.Response(200, json=[])
        self.calls = 0
        self.now = 0.0

        def answer(request):
            self.calls += 1
            self.assertEqual(request.url.path, "/api/v1/harrbor/alerts")
            if isinstance(self.reply, Exception):
                raise self.reply
            return self.reply

        app = FastAPI()
        app.include_router(create_notices_router(NoticesConfig(
            require_auth=lambda: None,
            transport=httpx.MockTransport(answer),
            clock=lambda: self.now,
        )))
        self.client = TestClient(app)

    def get(self):
        self.now += 100
        return self.client.get("/api/v1/notices").json()["notices"]

    def test_says_what_fell(self):
        self.reply = httpx.Response(200, json=[
            alert(id="0", at="2026-12-20T01:00:00Z", name="Bitcoin", currency="USD", price=0.5, high=1.25),
            alert(),
            {"id": "broken"},
        ])
        newest, older = self.get()
        self.assertEqual(newest, {
            "id": "1", "app": "wealthfolio:harrbor", "title": "Gold (1 tola) is down 10%",
            "message": "Now PKR 390,000. It was PKR 440,000 on 21 December.",
            "at": "2026-12-23T15:09:42Z",
        })
        self.assertIn("USD 0.50", older["message"])

    def test_nothing_to_say_when_the_app_is_not_there(self):
        for reply in (httpx.ConnectError("no"), httpx.Response(404), httpx.Response(200, text="<html>"),
                      httpx.Response(200, json={"a": 1})):
            self.reply = reply
            self.assertEqual(self.get(), [])

    def test_many_phones_cost_one_request_a_minute(self):
        self.get()
        self.client.get("/api/v1/notices")
        self.assertEqual(self.calls, 1)

    def test_needs_signing_in(self):
        def refuse():
            raise HTTPException(401)
        app = FastAPI()
        app.include_router(create_notices_router(NoticesConfig(require_auth=refuse)))
        self.assertEqual(TestClient(app).get("/api/v1/notices").status_code, 401)


if __name__ == "__main__":
    unittest.main()
