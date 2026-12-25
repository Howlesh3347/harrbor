"""Unit tests for harrbor-api v0.3.0 SQLite, Files, Photos, and Queue APIs."""

import asyncio
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

from fastapi import HTTPException, UploadFile

API_PATH = Path(__file__).resolve().parent.parent / "app.py"
sys.path.insert(0, str(API_PATH.parent))


def _load_api(db_path: str, gdrive_root: str):
    os.environ["HARRBOR_DB_FILE"] = db_path
    os.environ["HARRBOR_GDRIVE_ROOT"] = gdrive_root
    os.environ["HARRBOR_GDRIVE_PERSONAL"] = str(Path(gdrive_root) / "Personal-Harrbor")
    os.environ["HARRBOR_GDRIVE_WORK"] = str(Path(gdrive_root) / "Work-Nextcloud")
    os.environ["HARRBOR_API_TOKEN"] = ""
    os.environ["HARRBOR_ENABLE_LEGACY_MEDIA"] = "0"
    os.environ["HARRBOR_INDEX_DISABLED"] = "1"
    spec = importlib.util.spec_from_file_location("harrbor_api_app_v3", API_PATH)
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module


class HarrborApiV3Tests(unittest.TestCase):
    def test_files_photos_queue_and_settings(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp) / "gdrive"
            (root / "Personal-Harrbor" / "Documents").mkdir(parents=True)
            (root / "Work-Nextcloud" / "Projects").mkdir(parents=True)

            api = _load_api(str(Path(tmp) / "harrbor.db"), str(root))

            health = api.health()
            self.assertTrue(health["ok"])
            self.assertEqual(health["version"], "0.9.0")
            self.assertTrue(health["db_ok"])

            # Browsers only accept a replacement script that is JavaScript.
            worker = api.retired_worker()
            self.assertTrue(worker.media_type == "text/javascript")
            self.assertIn(b"registration.unregister()", worker.body)
            self.assertEqual(worker.headers["cache-control"], "no-store")
            self.assertFalse(health["kvm_required"])
            self.assertFalse(health["immich_required"])

            # Settings round-trip
            payload = {
                "shared": {"hub.display_name": "Talha"},
                "overrides": {"desktop": {"hub.launcher_layout": "grid"}, "android": {}},
            }
            api.put_settings(payload)
            self.assertEqual(
                json.dumps(api.get_settings(), sort_keys=True),
                json.dumps(payload, sort_keys=True),
            )

            # Files listing, traversal guard, and Work read-only enforcement
            listing = api.files_list("/Personal-Harrbor")
            self.assertFalse(listing["read_only"])
            self.assertEqual(listing["entries"][0]["name"], "Documents")

            created = api.files_mkdir({"path": "/Personal-Harrbor/Notes"})
            self.assertTrue(created["ok"])
            self.assertTrue((root / "Personal-Harrbor" / "Notes").is_dir())

            work_list = api.files_list("/Work-Nextcloud")
            self.assertTrue(work_list["read_only"])
            with self.assertRaises(HTTPException) as ctx:
                api.files_mkdir({"path": "/Work-Nextcloud/ShouldFail"})
            self.assertEqual(ctx.exception.status_code, 403)

            with self.assertRaises(HTTPException) as trav:
                api.files_list("/Personal-Harrbor/../Work-Nextcloud")
            self.assertEqual(trav.exception.status_code, 400)

            quota = api.files_quota()
            self.assertTrue(quota["mounted"])

            # Photos upload + auto WebP thumbnail + dedupe + stacking (when Pillow available)
            if api.Image is not None:
                buf = io.BytesIO()
                api.Image.new("RGB", (600, 400), color=(20, 40, 80)).save(buf, format="PNG")
                raw_png = buf.getvalue()

                up = asyncio.run(
                    api.upload_photo(
                        file=UploadFile(filename="sample.png", file=io.BytesIO(raw_png)),
                        title="Sample",
                        stack_with_id="",
                        upscaled_label="Wonder 4 · 6x",
                        compress_webp=True,
                    )
                )
                self.assertTrue(up["ok"])
                self.assertFalse(up["duplicate"])
                self.assertTrue(
                    (root / "Personal-Harrbor" / "Photos" / "_thumbs" / f"{up['id']}.webp").exists()
                )

                dup = asyncio.run(
                    api.upload_photo(
                        file=UploadFile(filename="sample_dup.png", file=io.BytesIO(raw_png)),
                        title="Sample Dup",
                        stack_with_id="",
                        upscaled_label="Wonder 4 · 6x",
                        compress_webp=True,
                    )
                )
                self.assertTrue(dup["duplicate"])
                self.assertEqual(dup["id"], up["id"])

            # Foto Scale queue lifecycle
            job = api.create_foto_job({"file_name": "ridge.png", "action": "cloudUpscale"})
            self.assertEqual(api.list_foto_jobs()["pending_count"], 1)
            api.update_foto_job(job["id"], {"status": "completed", "progress": 1.0})
            self.assertEqual(api.list_foto_jobs()["pending_count"], 0)
            self.assertEqual(api.clear_completed_foto_jobs()["removed"], 1)

            # Look wallpapers listing, accent extraction, and upload
            if api.Image is not None:
                wp_buf = io.BytesIO()
                api.Image.new("RGB", (64, 64), color=(0, 180, 200)).save(wp_buf, format="PNG")
                wp_up = asyncio.run(
                    api.upload_look_wallpaper(
                        file=UploadFile(filename="ocean-cat.png", file=io.BytesIO(wp_buf.getvalue()))
                    )
                )
                self.assertTrue(wp_up["ok"])
                self.assertTrue(wp_up["accent_hex"].startswith("#"))
                wp_list = api.list_look_wallpapers()["wallpapers"]
                self.assertEqual(len(wp_list), 1)
                self.assertEqual(wp_list[0]["group"], "yours")
                with self.assertRaises(HTTPException):
                    api.get_look_wallpaper("invalid", "ocean-cat.png")

                # Small copies beside the original never replace it.
                folder = api.WALLPAPERS_ROOT / "yours"
                api.Image.new("RGB", (16, 10)).save(folder / "ocean-cat-1600.webp")
                api.Image.new("RGB", (8, 5)).save(folder / "ocean-cat-thumb.jpg")
                wp_list = api.list_look_wallpapers()["wallpapers"]
                self.assertEqual([w["id"] for w in wp_list], ["yours/ocean-cat.png"])
                self.assertEqual(len(wp_list[0]["paths"]), 3)
                thumb = api.get_look_wallpaper_thumb("yours", "ocean-cat.png")
                self.assertIn("wallpaper-thumbs", str(thumb.path))
                # With only a small copy, that copy is still listed.
                (folder / "ocean-cat.png").unlink()
                wp_list = api.list_look_wallpapers()["wallpapers"]
                self.assertEqual([w["id"] for w in wp_list], ["yours/ocean-cat-1600.webp"])

            # Password + optional TOTP 2FA auth lifecycle
            self.assertFalse(api.auth_status()["password_set"])
            setup = api.auth_setup({"password": "correct-horse-battery", "device_name": "Test PC"})
            self.assertTrue(setup["ok"])
            self.assertTrue(setup["token"].startswith("hbr_"))
            self.assertTrue(api.auth_status()["password_set"])
            self.assertFalse(api.auth_status()["totp_enabled"])

            class _FakeClient:
                def __init__(self, host: str) -> None:
                    self.host = host

            class _FakeRequest:
                def __init__(self, ip: str = "127.0.0.1") -> None:
                    self.headers = {"cf-connecting-ip": ip}
                    self.client = _FakeClient(ip)

            login_plain = api.auth_login(
                {"password": "correct-horse-battery", "device_name": "Phone"},
                _FakeRequest(),
            )
            self.assertFalse(login_plain["requires_2fa"])
            self.assertTrue(login_plain["token"].startswith("hbr_"))

            with self.assertRaises(HTTPException):
                api.auth_login({"password": "wrong-password"}, _FakeRequest())

            # Verify legacy media endpoints are disabled by default
            with self.assertRaises(HTTPException) as disabled_ctx:
                api.require_legacy_media()
            self.assertEqual(disabled_ctx.exception.status_code, 410)

            enroll = api.auth_enroll_2fa()
            self.assertTrue(enroll["otpauth_uri"].startswith("otpauth://totp/"))
            valid_code = api._totp_at(enroll["secret"], int(__import__("time").time() // 30))
            enabled = api.auth_enable_2fa({"code": valid_code})
            self.assertTrue(enabled["totp_enabled"])
            self.assertEqual(len(enabled["recovery_codes"]), 8)

            # Per-IP rate limiting: exhausting IP A must NOT block IP B
            for _ in range(10):
                api._record_login_failure("1.2.3.4")
            with self.assertRaises(HTTPException) as rl:
                api._check_login_rate_limit("1.2.3.4")
            self.assertEqual(rl.exception.status_code, 429)
            api._check_login_rate_limit("5.6.7.8")  # should NOT raise

            # Recovery code single-use verification
            login_rec = api.auth_login(
                {"password": "correct-horse-battery", "device_name": "Backup PC"},
                _FakeRequest("9.9.9.9"),
            )
            self.assertTrue(login_rec["requires_2fa"])
            first_recovery = enabled["recovery_codes"][0]
            rec_ok = api.auth_verify_2fa(
                {"challenge_id": login_rec["challenge_id"], "code": first_recovery},
                _FakeRequest("9.9.9.9"),
            )
            self.assertTrue(rec_ok["used_recovery_code"])
            login_rec2 = api.auth_login(
                {"password": "correct-horse-battery", "device_name": "Retry PC"},
                _FakeRequest("9.9.9.9"),
            )
            with self.assertRaises(HTTPException):
                api.auth_verify_2fa(
                    {"challenge_id": login_rec2["challenge_id"], "code": first_recovery},
                    _FakeRequest("9.9.9.9"),
                )

            login_2fa = api.auth_login(
                {"password": "correct-horse-battery", "device_name": "Laptop"},
                _FakeRequest("9.9.9.9"),
            )
            self.assertTrue(login_2fa["requires_2fa"])
            verified = api.auth_verify_2fa(
                {"challenge_id": login_2fa["challenge_id"], "code": valid_code},
                _FakeRequest("9.9.9.9"),
            )
            self.assertTrue(verified["token"].startswith("hbr_"))

            sessions = api.auth_list_sessions()["sessions"]
            self.assertGreaterEqual(len(sessions), 2)
            api.auth_revoke_session(sessions[0]["id"])
            api.auth_disable_2fa({"password": "correct-horse-battery", "code": valid_code})
            self.assertFalse(api.auth_status()["totp_enabled"])

            # Provider-neutral backup status, policy validation, and manual trigger
            b_status = api.get_backups_status()
            self.assertFalse(b_status["configured"])
            self.assertEqual(b_status["provider_type"], "sftp")
            self.assertFalse(b_status["pending_run"])

            saved_policy = api.update_backups_config(
                {
                    "target_name": "Backblaze Vault",
                    "provider_type": "b2",
                    "schedule": "Daily 03:00 UTC",
                    "keep_daily": 14,
                    "keep_weekly": 6,
                    "keep_monthly": 12,
                }
            )
            self.assertTrue(saved_policy["ok"])

            b_status_after = api.get_backups_status()
            self.assertEqual(b_status_after["target_name"], "Backblaze Vault")
            self.assertEqual(b_status_after["provider_type"], "b2")
            self.assertEqual(b_status_after["retention"]["daily"], 14)

            with self.assertRaises(HTTPException) as bad_prov:
                api.update_backups_config({"target_name": "X", "provider_type": "dropbox"})
            self.assertEqual(bad_prov.exception.status_code, 400)

            with self.assertRaises(HTTPException) as bad_ret:
                api.update_backups_config(
                    {"target_name": "X", "provider_type": "sftp", "keep_daily": 0}
                )
            self.assertEqual(bad_ret.exception.status_code, 400)

            trig = api.trigger_backup_run()
            self.assertTrue(trig["queued"])
            self.assertTrue(api.get_backups_status()["pending_run"])

            # MCP control bridge: unavailable fallback + validation + live AF_UNIX mock
            api.MCP_CTL_SOCKET = Path(tmp) / "missing-mcp-ctl.sock"
            mcp_missing = api.get_mcp_status()
            self.assertFalse(mcp_missing["available"])
            with self.assertRaises(HTTPException) as mcp_503:
                api.stop_mcp()
            self.assertEqual(mcp_503.exception.status_code, 503)
            with self.assertRaises(HTTPException) as bad_ttl:
                api.create_mcp_token({"label": "x", "ttl_hours": 0})
            self.assertEqual(bad_ttl.exception.status_code, 400)
            with self.assertRaises(HTTPException) as bad_tid:
                api.revoke_mcp_token("bad/../id")
            self.assertEqual(bad_tid.exception.status_code, 400)

            import socket as _sock
            import socketserver
            import threading

            if hasattr(_sock, "AF_UNIX") and hasattr(socketserver, "UnixStreamServer"):
                sock_file = Path(tmp) / "mcp-ctl.sock"
                state = {"active": True, "tokens": []}

                class _MockHandler(socketserver.StreamRequestHandler):
                    def handle(self) -> None:
                        req = json.loads(self.rfile.readline().decode("utf-8"))
                        act = req.get("action")
                        if act == "status":
                            resp = {"ok": True, "available": True, "service_active": state["active"], "connection_tokens": state["tokens"]}
                        elif act == "stop":
                            state["active"] = False
                            resp = {"ok": True, "available": True, "service_active": False}
                        elif act == "start":
                            state["active"] = True
                            resp = {"ok": True, "available": True, "service_active": True}
                        elif act == "create_token":
                            tok = {"id": "abc123", "label": req["label"], "token": "hbr_mcp_mock", "ttl_hours": req["ttl_hours"]}
                            state["tokens"].append({"id": "abc123", "label": req["label"], "active": True})
                            resp = {"ok": True, **tok}
                        elif act == "revoke_token":
                            resp = {"ok": True, "revoked": True, "token_id": req["token_id"]}
                        elif act == "revoke_all":
                            state["tokens"].clear()
                            resp = {"ok": True, "available": True, "service_active": state["active"], "revoked": {"connection_tokens": 1}}
                        else:
                            resp = {"ok": False, "error": "unknown"}
                        self.wfile.write((json.dumps(resp) + "\n").encode("utf-8"))
                        self.wfile.flush()

                with socketserver.UnixStreamServer(str(sock_file), _MockHandler) as srv:
                    t = threading.Thread(target=srv.serve_forever, daemon=True)
                    t.start()
                    try:
                        api.MCP_CTL_SOCKET = sock_file
                        self.assertTrue(api.get_mcp_status()["service_active"])
                        self.assertFalse(api.stop_mcp()["service_active"])
                        self.assertTrue(api.start_mcp()["service_active"])
                        created = api.create_mcp_token({"label": "Dev CLI", "ttl_hours": 24})
                        self.assertEqual(created["token"], "hbr_mcp_mock")
                        self.assertTrue(api.revoke_mcp_token("abc123")["revoked"])
                        self.assertTrue(api.revoke_all_mcp_tokens()["ok"])
                    finally:
                        srv.shutdown()



class TelemetryTest(unittest.TestCase):
    def test_cpu_percent_follows_recent_work(self) -> None:
        import app as api

        self.assertEqual(api._cpu_percent_between((100, 1000), (150, 1100)), 50.0)
        self.assertEqual(api._cpu_percent_between((100, 1000), (100, 1100)), 0.0)
        self.assertEqual(api._cpu_percent_between((100, 1000), (100, 1000)), 0.0)

    def test_wallpaper_names_are_plain_words(self) -> None:
        import app as api

        for file, name in {
            "01-the-astrocat-sd.jpg": "The Astrocat",
            "03-cat-silhouette-in-twilight-forest-qg.jpg": "Cat Silhouette In Twilight Forest",
            "ocean-cat.png": "Ocean Cat",
            "07.jpg": "Umbrel 07",
        }.items():
            self.assertEqual(api._human_wallpaper_name(file), name)

    def test_portfolio_is_gone(self) -> None:
        import app as api

        paths = {getattr(r, "path", "") for r in api.app.routes}
        self.assertFalse([p for p in paths if "portfolio" in p])


if __name__ == "__main__":
    unittest.main()
