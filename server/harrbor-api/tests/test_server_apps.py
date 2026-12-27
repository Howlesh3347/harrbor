"""Server apps: every call Harrbor makes to Runtipi, and what it refuses."""

import json
import stat
import tempfile
import unittest
from pathlib import Path
import sys

import httpx
from fastapi import FastAPI
from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from server_apps import ServerAppsConfig, create_server_apps_router  # noqa: E402

KEY = "rtm_" + "0" * 36 + "_" + "x" * 43
OP = "11111111-2222-3333-4444-555555555555"
INFO = {
    "name": "Notes", "short_desc": "Write", "description": "Long", "version": "2.0", "exposable": True, "no_gui": False,
    "form_fields": [
        {"type": "email", "label": "Email", "env_variable": "NOTES_EMAIL", "required": True},
        {"type": "number", "label": "Limit", "env_variable": "NOTES_LIMIT", "default": 5},
        {"type": "random", "label": "Secret", "env_variable": "NOTES_SECRET", "required": True},
    ],
}


class FakeRuntipi:
    def __init__(self) -> None:
        self.calls: list[tuple[str, dict]] = []
        self.down = False
        self.stream = False
        self.accept = KEY

    def __call__(self, request: httpx.Request) -> httpx.Response:
        if self.down:
            raise httpx.ConnectError("refused")
        assert request.headers["host"] == "localhost"
        if request.url.path.endswith("/image"):
            return httpx.Response(200 if "notes" in request.url.path else 404, content=b"jpg")
        if request.headers["authorization"] != f"Bearer {self.accept}":
            return httpx.Response(401, json={"message": "Invalid"})
        body = json.loads(request.content)
        name, args = body["params"]["name"], body["params"]["arguments"]
        self.calls.append((name, args))
        app = {"urn": "notes:shop", "name": "Notes", "status": "running", "version": 1,
               # Runtipi adds its inner port; nobody outside can use it.
               "accessUrls": {"exposed": "https://notes.example.com:8543", "direct": None, "local": None}}
        answers = {
            "list_apps": {"apps": [app]},
            "search_apps": {"data": [{"urn": "notes:shop", "name": "Notes", "short_desc": "Write",
                                      "compatibility": {"compatible": None}}], "total": 1, "nextCursor": None},
            "get_app": {"app": {"status": "running", "version": 1}, "info": INFO,
                        "metadata": {"latestVersion": 2, "latestDockerVersion": "2.1"},
                        "compatibility": {"compatible": True}, "accessUrls": app["accessUrls"]},
            "get_operation": {"operationId": OP, "status": "succeeded", "message": "done", "phase": "x",
                              "command": "install", "urn": "notes:shop"},
        }
        result = answers.get(name, {"operationId": OP, "requestId": OP, "urn": "notes:shop", "status": "queued"})
        payload = {"structuredContent": result, "content": []}
        if name == "stop_app":
            payload = {"isError": True, "structuredContent": {"error": {"message": json.dumps({"message": "App is busy"})}}}
        message = {"jsonrpc": "2.0", "id": body["id"], "result": payload}
        if self.stream:
            return httpx.Response(200, headers={"content-type": "text/event-stream"},
                                  text=f"event: message\ndata: {json.dumps(message)}\n\n")
        return httpx.Response(200, json=message)


class ServerAppsTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.fake = FakeRuntipi()
        self.log: list[str] = []
        self.data = Path(self.tmp.name)
        app = FastAPI()
        app.include_router(create_server_apps_router(ServerAppsConfig(
            require_auth=lambda: None, log_event=lambda *a: self.log.append(" ".join(a)),
            data_dir=self.data, domain="example.com", transport=httpx.MockTransport(self.fake))))
        self.api = TestClient(app)

    def connect(self) -> None:
        self.assertEqual(self.api.put("/api/v1/apps/connection", json={"key": KEY}).status_code, 200)

    def test_key_is_checked_kept_private_and_never_returned(self) -> None:
        self.assertEqual(self.api.get("/api/v1/apps").json()["detail"]["code"], "not_connected")
        self.assertEqual(self.api.put("/api/v1/apps/connection", json={"key": "hello"}).status_code, 400)
        wrong = "rtm_" + "1" * 36 + "_" + "y" * 43
        self.assertEqual(self.api.put("/api/v1/apps/connection", json={"key": wrong}).json()["detail"]["code"], "key_rejected")
        self.assertFalse((self.data / "runtipi_key").exists())
        self.connect()
        self.assertEqual(stat.S_IMODE((self.data / "runtipi_key").stat().st_mode), 0o600)
        self.assertNotIn(KEY, self.api.get("/api/v1/apps/connection").text + " ".join(self.log))
        self.api.delete("/api/v1/apps/connection")
        self.assertFalse(self.api.get("/api/v1/apps/connection").json()["connected"])

    def test_expired_key_and_stopped_runtipi_are_told_apart(self) -> None:
        self.connect()
        self.fake.accept = "other"
        r = self.api.get("/api/v1/apps")
        self.assertEqual((r.status_code, r.json()["detail"]["code"]), (409, "key_rejected"))
        self.fake.down = True
        self.assertEqual(self.api.get("/api/v1/apps/connection").json()["code"], "offline")

    def test_lists_searches_and_describes(self) -> None:
        self.connect()
        for self.fake.stream in (False, True):
            self.assertEqual(self.api.get("/api/v1/apps").json()["apps"],
                             [{"urn": "notes:shop", "name": "Notes", "status": "running", "url": "https://notes.example.com",
                               "update": "2.1"}])
        # Asked once, not every time the list is shown.
        self.assertEqual([c[0] for c in self.fake.calls].count("get_app"), 1)
        self.assertTrue(self.api.get("/api/v1/apps/search", params={"q": "no"}).json()["apps"][0]["compatible"])
        self.assertEqual(self.fake.calls[-1], ("search_apps", {"pageSize": 36, "query": "no"}))
        self.api.get("/api/v1/apps/search", params={"category": "finance"})
        self.assertEqual(self.fake.calls[-1], ("search_apps", {"pageSize": 36, "category": "finance"}))
        self.assertEqual(self.api.get("/api/v1/apps/search", params={"category": "../x"}).status_code, 400)
        d = self.api.get("/api/v1/apps/notes:shop").json()
        self.assertEqual([f["id"] for f in d["fields"]], ["NOTES_EMAIL", "NOTES_LIMIT"])
        self.assertEqual((d["address"], d["update_available"], d["new_version"]), ("notes", True, "2.1"))

    def test_install_opens_no_port_and_uses_the_apps_own_address(self) -> None:
        self.connect()
        url = "/api/v1/apps/notes:shop/install"
        missing = self.api.post(url, json={"address": "notes", "values": {}})
        self.assertEqual(missing.json()["detail"]["message"], "Email is needed.")
        for bad in ("api", "Runtipi", "no spaces", "-x", ""):
            self.assertEqual(self.api.post(url, json={"address": bad, "values": {"NOTES_EMAIL": "a@b.c"}}).status_code, 400, bad)
        self.assertEqual(self.api.post(url, json={"address": "notes", "values": {"PATH": "x"}}).status_code, 400)
        self.assertNotIn("install_app", [c[0] for c in self.fake.calls])
        ok = self.api.post(url, json={"address": "notes", "values": {"NOTES_EMAIL": "a@b.c", "NOTES_LIMIT": "9"}})
        self.assertEqual(ok.json(), {"operation": OP})
        self.assertEqual(self.fake.calls[-1][1]["form"], {
            "openPort": False, "NOTES_EMAIL": "a@b.c", "NOTES_LIMIT": 9,
            "exposed": True, "domain": "notes.example.com", "enableAuth": True})
        self.assertEqual(self.api.get(f"/api/v1/apps/operations/{OP}").json()["status"], "succeeded")

    def test_apps_without_their_own_sign_in_are_always_protected(self) -> None:
        self.connect()
        for store, protect in (("shop", False), ("harrbor", True)):
            self.assertIs(self.api.get(f"/api/v1/apps/notes:{store}").json()["must_protect"], protect)
            self.api.post(f"/api/v1/apps/notes:{store}/install",
                          json={"address": "notes", "protect": False, "values": {"NOTES_EMAIL": "a@b.c"}})
            self.assertIs(self.fake.calls[-1][1]["form"]["enableAuth"], protect)

    def test_actions(self) -> None:
        self.connect()
        self.assertEqual(self.api.post("/api/v1/apps/notes:shop/uninstall").json(), {"operation": OP})
        self.assertEqual(self.fake.calls[-1], ("uninstall_app", {"urn": "notes:shop", "removeBackups": False}))
        self.api.post("/api/v1/apps/notes:shop/update")
        self.assertTrue(self.fake.calls[-1][1]["performBackup"])
        busy = self.api.post("/api/v1/apps/notes:shop/stop")
        self.assertEqual((busy.status_code, busy.json()["detail"]["message"]), (400, "App is busy"))
        self.assertEqual(self.api.post("/api/v1/apps/notes:shop/reset").status_code, 404)
        self.assertEqual(self.api.post("/api/v1/apps/bad urn/start").status_code, 400)

    def test_logo(self) -> None:
        self.assertEqual(self.api.get("/api/v1/apps/notes:shop/logo").content, b"jpg")
        self.assertEqual(self.api.get("/api/v1/apps/other:shop/logo").status_code, 404)


if __name__ == "__main__":
    unittest.main()
